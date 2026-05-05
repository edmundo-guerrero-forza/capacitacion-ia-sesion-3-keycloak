#!/bin/sh

export VAULT_ADDR='http://127.0.0.1:8200'

echo "Vault: Iniciando 2."
while true; do
  INIT_JSON=$(vault operator init -key-shares=5 -key-threshold=3 -format=json 2>&1)
  echo "INIT_JSON: $INIT_JSON"
  if echo "$INIT_JSON" | grep -q 'unseal_keys_b64'; then
    echo "Vault: Inicializado 2."
    break
  fi
  echo "Vault: No inicializado 2, esperando 2 segundos..."
  sleep 2
done

# echo "Vault: Esperando a que Vault esté inicializado..."
# while true; do
#   if vault status 2>&1 | grep -q 'Initialized.*true'; then
echo "Vault: Ya está inicializado."
break
#   fi
#   echo "Vault: No inicializado, esperando 2 segundos..."
#   sleep 2
# done

UNSEAL_KEY_1=$(echo "$INIT_JSON" | sed -n '/"unseal_keys_b64"/,$p' | grep -o '"[^"]\+"' | sed -n '2s/"//gp')
UNSEAL_KEY_2=$(echo "$INIT_JSON" | sed -n '/"unseal_keys_b64"/,$p' | grep -o '"[^"]\+"' | sed -n '3s/"//gp')
UNSEAL_KEY_3=$(echo "$INIT_JSON" | sed -n '/"unseal_keys_b64"/,$p' | grep -o '"[^"]\+"' | sed -n '4s/"//gp')
ROOT_TOKEN=$(echo "$INIT_JSON" | sed -n 's/.*"root_token":\s*"\([^"]*\)".*/\1/p')
# echo "INIT_JSON: $INIT_JSON"
# echo "UNSEAL_KEY_1: $UNSEAL_KEY_1"
# echo "UNSEAL_KEY_2: $UNSEAL_KEY_2"
# echo "UNSEAL_KEY_3: $UNSEAL_KEY_3"
# echo "ROOT_TOKEN: $ROOT_TOKEN"
echo "Vault: Claves Recuperadas"

vault operator unseal $UNSEAL_KEY_1
vault operator unseal $UNSEAL_KEY_2
vault operator unseal $UNSEAL_KEY_3
echo "Vault: Desbloqueado"

export VAULT_TOKEN=$ROOT_TOKEN
echo "Vault: Token Exportado"

http://localhost:8080/realms/vault-realm/.well-known/openid-configuration;

until wget -q --spider $KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration; do
  echo "Vault: OIDC Servidor Esperando..."
  sleep 2
done
echo "Vault: OIDC Servidor Disponible"

vault auth enable oidc || true
echo "Vault: OIDC Habilitado"

vault write auth/oidc/config \
  oidc_discovery_url="$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" \
  oidc_client_id="$KEYCLOAK_CLIENT_ID" \
  oidc_client_secret="$KEYCLOAK_CLIENT_SECRET"
echo "Vault: OIDC Configurado"

vault write auth/oidc/role/keycloak \
  bound_audiences="vault" \
  allowed_redirect_uris="$VAULT_ADDR_PUBLIC/ui/vault/auth/oidc/oidc/callback" \
  allowed_redirect_uris="http://localhost:8250/oidc/callback" \
  user_claim="sub" \
  groups_claim='roles'
echo "Vault: OIDC Role Configurado"

vault auth enable jwt || true
echo "Vault: JWT Habilitado"

vault write auth/jwt/config \
  oidc_discovery_url="$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" \
  bound_issuer="$KEYCLOAK_URL/realms/$KEYCLOAK_REALM"
echo "Vault: JWT Configurado"

vault write auth/jwt/role/keycloak \
  role_type="jwt" \
  user_claim="sub" \
  bound_audiences="vault" \
  groups_claim='roles'
echo "Vault: JWT Role Configurado"

vault policy write admin - <<EOF
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
EOF
echo "Vault: Politica Creado"

canonical_id=$(vault write -format=json identity/group name="admin" type="external" policies="admin" \
  | sed -n 's/.*"id": "\(.*\)".*/\1/p')
echo "Vault: Grupo Creado"
echo "canonical_id: $canonical_id"

accessor=$(vault auth list -format=json \
  | sed -n '/"oidc\/"/,/}/p' \
  | sed -n 's/.*"accessor": "\(.*\)".*/\1/p')
echo "Vault: ACCESOR recuperado"
echo "accessor: $accessor"

vault write identity/group-alias \
  name="admin" \
  mount_accessor="$accessor" \
  canonical_id="$canonical_id"
echo "Vault: Alias Creado"
```