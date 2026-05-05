# Keycloak + Vault en Kubernetes (Kind)

Guia paso a paso para levantar **Keycloak** (gestion de identidad) y **HashiCorp Vault** (gestion de secretos) en un cluster local de Kubernetes usando **Kind** (Kubernetes in Docker) en Windows 11.

## Arquitectura

```
+-----------------------------------------------------------+
|                   Cluster Kind (K8s)                      |
|                                                           |
|  +-- Namespace: keycloak ---+  +-- Namespace: vault ----+ |
|  |  PostgreSQL -> Keycloak  |  |  PostgreSQL -> Vault   | |
|  |              :8080       |  |              :8200      | |
|  +--------------------------+  +-------------------------+ |
|                                                           |
|          Vault usa Keycloak como proveedor OIDC           |
+-----------------------------------------------------------+
         | port-forward :8080          | port-forward :8200
         v                             v
    Tu navegador                  Tu navegador
```

## Requisitos previos

Asegurate de tener instalado y corriendo:

| Herramienta    | Verificar con    | Notas                              |
| -------------- | ---------------- | ---------------------------------- |
| Docker Desktop | `docker version` | Debe estar **corriendo**           |
| Kind           | `kind version`   |                                    |
| kubectl        | `kubectl version`|                                    |

> Abre una terminal de **PowerShell** para ejecutar todos los comandos.

---

## Paso 0: Obtener tu IP local

Necesitas la IP real de tu equipo (NO `localhost` ni `127.0.0.1`).

```powershell
ipconfig
```

Busca tu adaptador de red activo (Wi-Fi o Ethernet) y copia la **Direccion IPv4** (ejemplo: `192.168.1.50`).

Guardala en una variable que usaremos en los siguientes pasos:

```powershell
$MI_IP = "192.168.1.50"   # <-- Reemplaza con TU IP
```

> **Por que necesito la IP?** Vault necesita comunicarse con Keycloak desde dentro del cluster. `localhost` desde un pod de Kubernetes apunta al pod mismo, no a tu maquina. La IP real permite que el trafico salga del cluster, llegue a tu maquina, y el port-forward lo redirija al pod de Keycloak.

---

## Paso 1: Crear el cluster de Kind

```powershell
kind create cluster --name capacitacion
```

Verifica que el cluster este activo:

```powershell
kubectl cluster-info
```

Deberias ver algo como: `Kubernetes control plane is running at https://127.0.0.1:XXXXX`

---

## Paso 2: Desplegar Keycloak

### 2.1 Crear el namespace

```powershell
kubectl apply -f ./keycloak/namespace.yaml
```

### 2.2 Crear secrets y configmap

```powershell
# Secret para PostgreSQL de Keycloak
kubectl create secret generic admin-pass-postgresql --from-literal=password='PASSWORD' -n keycloak

# Secret para el usuario admin de Keycloak
kubectl create secret generic admin-pass-keycloak --from-literal=password='PASSWORD' -n keycloak

# ConfigMap con la URL publica de Keycloak (usa tu IP)
kubectl create configmap public-keycloak --from-literal=hostname="http://${MI_IP}:8080" -n keycloak
```

### 2.3 Desplegar

```powershell
kubectl apply -f ./keycloak/keycloak.yaml
```

### 2.4 Esperar a que los pods esten listos

```powershell
kubectl get pods -n keycloak -w
```

Espera hasta que **ambos** pods esten en `Running` y `READY 1/1`:

```
NAME                                    READY   STATUS    RESTARTS   AGE
keycloak-0                              1/1     Running   0          3m
postgresql-keycloak-xxxxxxxxx-xxxxx     1/1     Running   0          3m
```

> Keycloak tarda **2-5 minutos** en arrancar. Es normal. Presiona `Ctrl+C` para salir del watch cuando ambos esten Running.

---

## Paso 3: Desplegar Vault

### 3.1 Crear el namespace

```powershell
kubectl apply -f ./vault/namespace.yaml
```

### 3.2 Generar el archivo de secrets de Vault

Este paso genera `vault/secrets.yaml` a partir de la plantilla. Contiene la configuracion HCL de Vault codificada en base64:

```powershell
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
$template = Get-Content ./vault/secrets.yaml.example -Raw
$result = $template -replace '\{\{content\}\}', $base64
$result | Out-File -Encoding utf8 "./vault/secrets.yaml"
```

### 3.3 Crear secrets

```powershell
# Secret de configuracion HCL de Vault
kubectl apply -f ./vault/secrets.yaml

# Secret para PostgreSQL de Vault
kubectl create secret generic admin-pass-postgresql --from-literal=password='PASSWORD' -n vault

# Secret del client OIDC (para la integracion Vault-Keycloak)
kubectl create secret generic vault-client-secret --from-literal=client-secret='vault-client-secret' -n vault
```

### 3.4 Desplegar

```powershell
kubectl apply -f ./vault/vault.yaml
```

### 3.5 Esperar a que los pods esten listos

```powershell
kubectl get pods -n vault -w
```

Espera hasta que `vault-0` y `postgresql-vault-xxx` esten en `Running`. Presiona `Ctrl+C` para salir.

---

## Paso 4: Abrir acceso a los servicios (port-forward)

Necesitas **3 ventanas de PowerShell** en total:

| Terminal   | Proposito                   |
| ---------- | --------------------------- |
| Terminal 1 | Comandos principales (esta) |
| Terminal 2 | Port-forward de Keycloak    |
| Terminal 3 | Port-forward de Vault       |

### Terminal 2: Port-forward de Keycloak

Abre una **nueva ventana de PowerShell** y ejecuta:

```powershell
kubectl port-forward --address 0.0.0.0 svc/keycloak -n keycloak 8080:8080
```

> `--address 0.0.0.0` es necesario para que Keycloak sea accesible desde tu IP (no solo localhost). Si Windows Firewall muestra un popup, **permite el acceso**.
>
> **No cierres esta ventana.** Dejala corriendo.

### Terminal 3: Port-forward de Vault

Abre **otra ventana de PowerShell** y ejecuta:

```powershell
kubectl port-forward svc/vault -n vault 8200:8200
```

> **No cierres esta ventana.** Dejala corriendo.

### Verificar acceso en el navegador

- **Keycloak:** Abre `http://TU_IP:8080` (ejemplo: `http://192.168.1.50:8080`)
  - Deberias ver la pagina de bienvenida de Keycloak
  - Click en **Administration Console**
  - Usuario: `admin` / Contrasena: `PASSWORD`

- **Vault:** Abre `http://localhost:8200`
  - Deberias ver la interfaz de Vault (todavia no puedes entrar, falta inicializarlo)

---

## Paso 5: Inicializar y desbloquear Vault

Vault necesita ser inicializado (genera claves maestras) y desbloqueado (unseal) antes de poder usarse.

### 5.1 Ejecutar el Job de inicializacion

Vuelve a tu **Terminal 1** (la principal):

```powershell
kubectl apply -f ./vault/job.yaml
```

### 5.2 Obtener las claves

Espera a que el job termine y luego extrae las claves:

```powershell
# Esperar a que el job termine (maximo 60 segundos)
kubectl wait --for=condition=complete job/vault-init -n vault --timeout=60s

# Leer las claves del log del job
$logs = (kubectl logs job/vault-init -n vault) -join "`n"
$jsonStr = $logs.Substring($logs.IndexOf('{'))
$json = $jsonStr | ConvertFrom-Json

$unseal1 = $json.unseal_keys_b64[0]
$unseal2 = $json.unseal_keys_b64[1]
$unseal3 = $json.unseal_keys_b64[2]
$token = $json.root_token

Write-Host ""
Write-Host "=========== GUARDA ESTAS CLAVES ==========="
Write-Host "Unseal Key 1: $unseal1"
Write-Host "Unseal Key 2: $unseal2"
Write-Host "Unseal Key 3: $unseal3"
Write-Host "Root Token:   $token"
Write-Host "============================================"
```

> **IMPORTANTE:** Copia y guarda el **Root Token** y las **Unseal Keys** en un lugar seguro. Las necesitaras cada vez que Vault se reinicie.

### 5.3 Desbloquear Vault (Unseal)

Vault requiere 3 de las 5 claves para desbloquearse:

```powershell
$env:VAULT_POD = kubectl get pod -n vault -l app=vault -o jsonpath='{.items[0].metadata.name}'

kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal1"
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal2"
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && vault operator unseal $unseal3"
```

Despues del tercer comando deberias ver `Sealed  false` en la salida. Vault esta desbloqueado.

### 5.4 Verificar en el navegador

Abre `http://localhost:8200` en tu navegador:

1. Selecciona metodo **Token**
2. Pega el **Root Token** que guardaste
3. Click en **Sign In**
4. Deberias ver el dashboard de Vault

---

## Paso 6: Configurar Keycloak para Vault

Este paso crea un **realm** en Keycloak con:
- Un **cliente OIDC** llamado `vault` (para que Vault pueda autenticar usuarios)
- Un **usuario de prueba** llamado `vaultuser`

### 6.1 Preparar el JSON del realm

```powershell
$realmJson = Get-Content ./vault/realm.json -Raw
```

### 6.2 Crear el realm en Keycloak

```powershell
# Obtener el nombre del pod de Keycloak
$env:KC_POD = kubectl get pod -n keycloak -l app=keycloak -o jsonpath='{.items[0].metadata.name}'

# Autenticarse en el CLI de Keycloak
kubectl exec -n keycloak $env:KC_POD -- /opt/keycloak/bin/kcadm.sh config credentials --server http://localhost:8080 --realm master --user admin --password PASSWORD

# Crear el realm con el cliente y usuario
$realmJson | kubectl exec -n keycloak -i $env:KC_POD -- /opt/keycloak/bin/kcadm.sh create realms -f -
```

> Si todo sale bien, veras un mensaje como `Created new realm with id 'vault-realm'`.

### 6.3 Verificar en Keycloak

En tu navegador, ve a `http://TU_IP:8080` y entra al **Administration Console**.

En el **menu superior izquierdo** (donde dice "master"), ahora deberia aparecer el realm **vault-realm**.

---

## Paso 7: Configurar Vault para usar Keycloak (OIDC)

Este paso conecta Vault con Keycloak para que los usuarios puedan autenticarse via OIDC.

### 7.1 Habilitar y configurar OIDC en Vault

```powershell
$env:VAULT_POD = kubectl get pod -n vault -l app=vault -o jsonpath='{.items[0].metadata.name}'

# Habilitar autenticacion OIDC
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault auth enable oidc"

# Configurar OIDC apuntando a Keycloak
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/oidc/config oidc_discovery_url='http://${MI_IP}:8080/realms/vault-realm' oidc_client_id='vault' oidc_client_secret='vault-client-secret'"

# Crear el rol OIDC
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/oidc/role/keycloak bound_audiences='vault' allowed_redirect_uris='http://localhost:8200/ui/vault/auth/oidc/oidc/callback' user_claim='sub' groups_claim='roles'"
```

### 7.2 Habilitar y configurar JWT en Vault

```powershell
# Habilitar autenticacion JWT
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault auth enable jwt"

# Configurar JWT apuntando a Keycloak
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/jwt/config oidc_discovery_url='http://${MI_IP}:8080/realms/vault-realm' bound_issuer='http://${MI_IP}:8080/realms/vault-realm'"

# Crear el rol JWT
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR='http://127.0.0.1:8200' && export VAULT_TOKEN=$token && vault write auth/jwt/role/keycloak role_type='jwt' user_claim='sub' bound_audiences='vault' groups_claim='roles'"
```

### 7.3 Crear politica de admin y grupo de identidad

Esto permite que los usuarios autenticados via OIDC tengan permisos en Vault:

```powershell
# Crear politica admin (acceso total)
$policy = @'
path "*" {
  capabilities = ["create", "read", "update", "delete", "list", "sudo"]
}
'@
$policy | kubectl exec -n vault -i $env:VAULT_POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault policy write admin -"

# Crear grupo de identidad externo vinculado a la politica admin
$canonical = kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault write -format=json identity/group name='admin' type='external' policies='admin'"
$canonicalJson = ($canonical -join "`n") | ConvertFrom-Json
$canonical_id = $canonicalJson.data.id

# Obtener el accessor del metodo OIDC
$accessorRaw = kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault auth list -format=json"
$accessorJson = ($accessorRaw -join "`n") | ConvertFrom-Json
$accessor_id = $accessorJson.'oidc/'.accessor

# Vincular el grupo con el metodo OIDC
kubectl exec -n vault $env:VAULT_POD -- sh -c "export VAULT_ADDR=http://127.0.0.1:8200 && export VAULT_TOKEN=$token && vault write identity/group-alias name='admin' mount_accessor='$accessor_id' canonical_id='$canonical_id'"
```

---

## Paso 8: Probar el login con OIDC

1. Abre `http://localhost:8200` en tu navegador
2. En el dropdown de metodo de autenticacion, selecciona **OIDC**
3. En **Role**, escribe: `keycloak`
4. Click en **Sign in with OIDC Provider**
5. Se abrira una ventana/popup de Keycloak pidiendo credenciales
6. Ingresa:
   - Usuario: `vaultuser`
   - Contrasena: `vaultpassword`
7. Deberias entrar a Vault autenticado via Keycloak

> Si el popup no abre o se bloquea, revisa que tu navegador no este bloqueando popups para localhost.

---

## Solucion de problemas

### Los pods no arrancan / quedan en Pending

```powershell
# Ver eventos y errores detallados
kubectl describe pod <nombre-del-pod> -n <namespace>

# Ver logs del contenedor
kubectl logs <nombre-del-pod> -n <namespace>
```

### Keycloak tarda mucho en arrancar

Es normal que tarde 2-5 minutos. Monitorea con:

```powershell
kubectl get pods -n keycloak -w
```

El pod pasa por: `Pending` -> `ContainerCreating` -> `Running` (pero aun no Ready) -> `Running 1/1`.

### El job vault-init falla

Si necesitas re-ejecutar la inicializacion:

```powershell
kubectl delete job vault-init -n vault
kubectl apply -f ./vault/job.yaml
```

> Solo puedes inicializar Vault **una vez**. Si ya fue inicializado y necesitas reiniciar, debes borrar los PersistentVolumeClaims de Vault y redesplegar.

### Port-forward se desconecta

Los port-forward se caen ocasionalmente. Simplemente vuelve a ejecutar el comando en la terminal correspondiente.

### OIDC login falla ("issuer mismatch" o similar)

1. Verifica que usaste la IP correcta: `echo $MI_IP`
2. Verifica que el port-forward de Keycloak usa `--address 0.0.0.0`
3. Prueba acceder a `http://TU_IP:8080/realms/vault-realm/.well-known/openid-configuration` desde tu navegador. Debes ver un JSON con la configuracion OIDC.

### Windows Firewall bloquea conexiones

Si al ejecutar el port-forward con `--address 0.0.0.0` aparece un popup de Windows Firewall, **permite el acceso** en redes privadas.

### Vault queda sellado despues de un reinicio

Cada vez que el pod de Vault se reinicia, queda sellado (sealed). Debes desbloquearlo de nuevo con las unseal keys (ver Paso 5.3).

### Cambio de IP

Si tu IP cambia (por ejemplo, al conectarte a otra red), necesitas:

```powershell
$MI_IP = "NUEVA_IP"

# Actualizar el configmap de Keycloak
kubectl delete configmap public-keycloak -n keycloak
kubectl create configmap public-keycloak --from-literal=hostname="http://${MI_IP}:8080" -n keycloak

# Reiniciar Keycloak para que tome el nuevo hostname
kubectl rollout restart statefulset keycloak -n keycloak

# Esperar a que Keycloak reinicie y luego reconfigurar OIDC en Vault (Paso 7.1)
```

---

## Limpieza

Para eliminar todo y empezar de cero:

```powershell
kind delete cluster --name capacitacion
```

Esto elimina el cluster completo con todos los pods, services, volumes, etc.

Si tambien quieres limpiar el archivo generado:

```powershell
Remove-Item ./vault/secrets.yaml
```

---

## Resumen de accesos

| Servicio          | URL                           | Credenciales              |
| ----------------- | ----------------------------- | ------------------------- |
| Keycloak Admin    | `http://TU_IP:8080`           | admin / PASSWORD          |
| Vault UI (Token)  | `http://localhost:8200`       | Root Token del Paso 5.2   |
| Vault UI (OIDC)   | `http://localhost:8200`       | vaultuser / vaultpassword |
