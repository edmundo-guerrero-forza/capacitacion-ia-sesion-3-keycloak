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

4. Aplicar manifiesto

```bash
kubectl apply -f ./keycloak/keycloak.yaml
```

5. Crear secrets para vault

```bash
kubectl create secret generic vault-client-secret --from-literal=password='vault-client-secret' -n keycloak
```