1. Aplicar manifiesto para crear el namespace

```bash
kubectl apply -f ./keycloak/namespace.yaml
```

2. Crear secrets para el postgresql ser keycloak

```bash
kubectl create secret generic admin-pass-postgresql --from-literal=password='PASSWORD' -n keycloak
```

3. Crear secrets para keycloak

```bash
kubectl create secret generic admin-pass-keycloak --from-literal=password='PASSWORD' -n keycloak
```

3. Crear config map para keycloak con la ip de tu computadora

```bash
kubectl create configmap public-keycloak --from-literal=hostname="http://{ip_de_tu_equipo}:8080" -n keycloak
```

4. Aplicar manifiesto

```bash
kubectl apply -f ./keycloak/keycloak.yaml
```

5. Crear secrets para vault

```bash
kubectl create secret generic vault-client-secret --from-literal=client-secret='vault-client-secret' -n vault
```

6. Generar la secrets de vault

```ps1
$content = @"
storage "postgresql" {
  connection_url = "postgres://vault:PASSWORD@postgresql-vault:5432/vault?sslmode=disable"
}

listener "tcp" {
  address = "0.0.0.0:8200"
  tls_disable = 1
}

api_addr = "http://127.0.0.1:8200"
cluster_addr = "https://127.0.0.1:8201"
ui = true
"@
$base64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($content))
$content = Get-Content ./vault/secrets.yaml.example -Raw
$result = $content -replace '\{\{content\}\}', $base64
echo $result | Out-File -Encoding utf8 "./vault/secrets.yaml"
```

7. Crear el namespace

```
kubectl apply -f ./vault/namespace.yaml
```

8. Crear la secret

- Crear secrets para la configuración de vault
```bash
kubectl apply -f ./vault/secrets.yaml
```

-  Crear secrets para el postgresql de vault

```bash
kubectl create secret generic admin-pass-postgresql --from-literal=password='PASSWORD' -n vault
```

10. Desplegar la aplicación en kubernets

```bash
kubectl apply -f ./vault/vault.yaml
```

11. Configurar keycloak


12. Generar la secrets de vault

```ps1
$content = @"
{
  "realm": "vault-realm",
  "enabled": true,
  "clients": [
    {
      "clientId": "vault",
      "enabled": true,
      "protocol": "openid-connect",
      "publicClient": false,
      "secret": "{{content}}",
      "redirectUris": [
        "http://localhost:8200/ui/vault/auth/oidc/oidc/callback"
      ],
      "webOrigins": [
        "*"
      ],
      "standardFlowEnabled": true,
      "directAccessGrantsEnabled": true,
      "serviceAccountsEnabled": true
    }
  ],
  "users": [
    {
      "username": "vaultuser",
      "enabled": true,
      "emailVerified": true,
      "credentials": [
        {
          "type": "password",
          "value": "{{password}}"
        }
      ]
    }
  ]
}
"@
$result = $content -replace '\{\{content\}\}', 'vault-client-secret'
$result = $result -replace '\{\{password\}\}', 'vaultpassword'

$env:POD=$(kubectl get pod -n keycloak -l app=keycloak -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n keycloak -it $env:POD -- sh -c `
"/opt/keycloak/bin/kcadm.sh config credentials \
--server http://localhost:8080 \
--realm master \
--user admin \
--password PASSWORD"


echo $result | kubectl exec -n keycloak -i $env:POD -- sh -c `
"/opt/keycloak/bin/kcadm.sh create realms -f -"

# echo $result | kubectl exec -n keycloak -i $env:POD -- sh -c ` "cat > /tmp/realm.json"
# echo $result | kubectl exec -n keycloak -i $env:POD -- sh -c "/opt/keycloak/bin/kc.sh import --file /tmp/realm.json"
```

13. Obtener las claves secretas del Vault

```ps1
kubectl apply -f ./vault/job.yaml -n vault
$result = kubectl logs job/vault-init -n vault
$result = $result -replace 'Inicializando Vault...', ''
$json = echo $result | ConvertFrom-Json
$unseal1 = $json.unseal_keys_b64[0]
$unseal2 = $json.unseal_keys_b64[1]
$unseal3 = $json.unseal_keys_b64[2]
$token = $json.root_token


kubectl port-forward svc/vault -n vault 8200:8200

$env:POD=$(kubectl get pod -n vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal1"
kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal2"
kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal3"
kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault auth enable oidc"

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/oidc/config \
  oidc_discovery_url='http://{ip_de_tu_equipo}:8080/realms/vault-realm' \
  oidc_client_id='vault' \
  oidc_client_secret='vault-client-secret'"

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/oidc/role/keycloak \
  bound_audiences='vault' \
  allowed_redirect_uris='http://localhost:8200/ui/vault/auth/oidc/oidc/callback' \
  user_claim='sub' \
  groups_claim='roles'"

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault auth enable jwt"

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/jwt/config \
  oidc_discovery_url='http://{ip_de_tu_equipo}:8080/realms/vault-realm' \
  bound_issuer='http://{ip_de_tu_equipo}:8080/realms/vault-realm'"

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/jwt/role/keycloak \
  role_type='jwt' \
  user_claim='sub' \
  bound_audiences='vault' \
  groups_claim='roles'"



$policy = @'
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
'@
echo $policy | kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault policy write admin -"

$canonical = kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault write -format=json identity/group name='admin' type='external' policies='admin'"
$json = $canonical | ConvertFrom-Json
$canonical_id = $json.data.id

$accessor = kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault auth list -format=json"
$json = $accessor | ConvertFrom-Json
$accessor_id=$json."oidc/".accessor

kubectl exec -n vault -i $env:POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault write identity/group-alias \
  name='admin' \
  mount_accessor='$accessor_id' \
  canonical_id='$canonical_id'"