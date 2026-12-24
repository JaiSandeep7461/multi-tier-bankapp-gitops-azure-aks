# Migration and operating notes

## GitOps sequence

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant Git as GitHub source repo
    participant Jen as Jenkins
    participant ACR as Azure Container Registry
    participant CD as GitOps repo
    participant Argo as Argo CD
    participant AKS as AKS

    Dev->>Git: Push application change
    Git->>Jen: Trigger pipeline
    Jen->>Jen: Maven verify, Trivy, SonarQube
    Jen->>ACR: Build, scan, push image
    Jen->>CD: Commit updated Kustomize image tag
    Argo->>CD: Poll / detect Git change
    Argo->>AKS: Reconcile desired manifests
    AKS->>ACR: Pull image using kubelet identity
```

## Identity and access

- Terraform creates an AKS cluster with a system-assigned control-plane identity and enables Azure RBAC.
- The AKS kubelet identity receives `AcrPull` scoped only to the project's ACR.
- Jenkins requires an ACR push identity with the least privilege supported by the registry configuration. Store its credentials in Jenkins Credentials; never put them in the Jenkinsfile.
- Jenkins requires Git write access to the GitOps repository. Use a fine-grained token or GitHub App restricted to that repository.
- Argo CD needs read access to the GitOps repository. For a private repository, configure a repository credential in Argo CD's repository settings or a Kubernetes Secret in the `argocd` namespace.
- The sample application manifests do not grant Jenkins Kubernetes cluster-admin. Argo CD is the deployer.

## Secret bootstrap

The GitOps manifests intentionally refer to `bankapp-db` but do not define a plaintext Secret. Create the secret out of band before first sync:

```bash
kubectl create namespace webapps
kubectl create secret generic bankapp-db -n webapps   --from-literal=mysql-root-password='<STRONG_UNIQUE_PASSWORD>'
```

For repeatable production operations, install the Azure Key Vault Secrets Store CSI Driver and use AKS Workload Identity to mount/sync a Key Vault secret. Ensure the secret is available in the namespace before the pods start.

## Source issues intentionally not hidden

- The supplied `application.properties` and Kubernetes manifests contained a hardcoded demo password. It has been removed from tracked configuration.
- The original Terraform used a security group ingress rule from `0.0.0.0/0` with all protocols/ports. This broad rule was not carried into Azure.
- The original MySQL Deployment had no PVC. It has been replaced with a single-replica StatefulSet and persistent disk.
- The original `pom.xml` pointed to a public IP for Nexus. It now uses `NEXUS_URL`.
- The source Spring Security configuration disables CSRF. That application-level behavior is unchanged to avoid silently altering form handling; it must be reviewed before any production exposure.
- The application is a demo banking application and is not suitable for real financial transactions without additional security and data-integrity engineering.
