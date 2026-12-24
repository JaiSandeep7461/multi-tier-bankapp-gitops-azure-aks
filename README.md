# Multi-Tier BankApp – GitOps on Azure AKS

This repository migrates the supplied AWS EKS / Jenkins / Argo CD multi-tier BankApp exercise to **Azure Kubernetes Service (AKS)** while retaining the original delivery model: Jenkins performs CI and updates a GitOps repository; Argo CD pulls the desired Kubernetes state and reconciles AKS.

## What was in the supplied archive

The input ZIP contained:
- `EKS-Terraform.zip`: AWS VPC, subnets, internet gateway, security groups, EKS, managed node group, and IAM roles.
- `Multi-Tier-BankApp-CI.zip`: Java 17 / Spring Boot banking application, Maven build, Dockerfile, and Jenkins-oriented CI assets.
- `Multi-Tier-BankApp-CD.zip`: Kubernetes Deployments and Services for the application and MySQL.
- `GitOps Project Steps & Pipeline.pdf`: Jenkins, SonarQube, Nexus, Trivy, EKS, Argo CD, and DNS workflow.

The project name is based on the application and the GitOps workflow described by the source materials: **Multi-Tier BankApp GitOps**.

## Target architecture

```mermaid
flowchart LR
    Dev[Developer] --> Git[GitHub source and GitOps repository]
    Git --> Jenkins[Jenkins CI]
    Jenkins --> Maven[Maven build and tests]
    Jenkins --> Scan[Trivy and SonarQube]
    Jenkins --> ACR[Azure Container Registry]
    Jenkins -->|commit image tag| Git
    Git --> Argo[Argo CD]
    Argo --> AKS[Azure Kubernetes Service]
    AKS --> App[BankApp Pods]
    AKS --> DB[MySQL StatefulSet]
    App --> DB
    AKS --> Monitor[Azure Monitor / Log Analytics]
```

Jenkins does **not** deploy directly to AKS. It builds, tests, scans, pushes the image to ACR, and commits the new image reference to Git. Argo CD observes the GitOps path and deploys the desired state. This preserves the pull-based GitOps approach from the source guide.

## AWS-to-Azure mapping

| Source design | Azure target | Migration notes |
|---|---|---|
| Amazon EKS | Azure Kubernetes Service | Managed control plane; Azure RBAC enabled |
| AWS VPC and subnets | Azure Virtual Network and subnet | AKS nodes use a dedicated subnet |
| EC2 worker nodes / EKS node group | AKS node pool | VM size and node count are configurable |
| IAM cluster/node roles | AKS managed identity and Azure RBAC | No long-lived AWS IAM roles |
| ECR (not present in Terraform source) | Azure Container Registry | AKS kubelet identity receives `AcrPull` |
| CloudWatch (not provisioned in source) | Azure Monitor + Log Analytics | AKS monitoring add-on enabled |
| Kubernetes MySQL Deployment | MySQL StatefulSet + Azure Disk CSI PVC | Preserves in-cluster MySQL model and adds persistent storage |
| Docker Hub image | ACR image | Jenkins pushes to ACR |
| Jenkins / SonarQube / Nexus on EC2 in guide | Retained CI tools; host on an Azure VM or managed external host | No Jenkins VM is provisioned by the AKS Terraform stack |
| Argo CD | Argo CD on AKS | Pull-based reconciliation retained |
| GoDaddy DNS to AWS load balancer | DNS CNAME to Azure ingress/LB DNS | Configure only after obtaining the real Azure endpoint |

## Repository layout

```text
.
├── application/              # Spring Boot app, Maven, Dockerfile and tests
├── terraform/                # Azure VNet, ACR, AKS, Log Analytics and RBAC
├── kubernetes/
│   ├── base/                 # Namespace, BankApp, MySQL StatefulSet and services
│   └── overlays/azure/       # ACR image overlay consumed by Argo CD
├── argocd/                   # Argo CD Application template
├── docs/                     # Source guide and operational notes
├── Jenkinsfile               # Jenkins CI + GitOps commit
└── licenses/
```

## Prerequisites

- Azure subscription with permission to create a resource group, VNet, AKS, ACR, Log Analytics workspace, and role assignments.
- Azure CLI, Terraform 1.6+, kubectl, Docker, Helm (for optional Argo CD Helm installation), and Git.
- A GitHub repository for this project and a Jenkins controller/agent with Maven 3, JDK 17, Docker, Trivy, Sonar Scanner, Kustomize, and Git.
- Jenkins plugins: Pipeline, Git, Credentials Binding, Config File Provider, Pipeline Maven Integration (optional Nexus publishing), SonarQube Scanner, Docker Pipeline, Workspace Cleanup, and Pipeline: Stage View.
- Jenkins credentials: `acr-credentials` (ACR push identity), `github-gitops` (Git write credential). If Nexus publishing is enabled, configure Maven settings file ID `global-settings` with server ID `nexus`.
- SonarQube server configured in Jenkins as `sonar`; Maven tool `maven3`; JDK tool `jdk17`; Sonar scanner tool `sonar-scanner`.

## 1. Provision Azure infrastructure

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
az login
az account set --subscription "<SUBSCRIPTION_ID>"
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply
```

The Terraform stack creates:
- Resource Group
- VNet and AKS subnet
- Log Analytics workspace
- Azure Container Registry (Basic SKU)
- AKS cluster with managed identity, Azure RBAC, autoscaling system node pool, and Azure Monitor integration
- `AcrPull` role assignment for the AKS kubelet identity

The ACR name includes a random suffix to satisfy Azure's global naming requirement. Retrieve outputs:

```bash
terraform output
```

Connect to AKS:

```bash
az aks get-credentials --resource-group "$(terraform output -raw resource_group_name)" --name "$(terraform output -raw aks_cluster_name)" --overwrite-existing
kubectl get nodes
```

The cluster uses the AKS-managed `managed-csi` StorageClass for the MySQL data volume.

### Terraform state

The default configuration uses local state for a lab. Do not share local state between engineers. For team use, configure an Azure Storage backend with a private storage account/container, RBAC, and state locking before applying. Never commit state files or `terraform.tfvars`.

## 2. Build and push the application image

Get the ACR login server from Terraform output:

```bash
cd ../
ACR_LOGIN_SERVER="$(cd terraform && terraform output -raw acr_login_server)"
az acr login --name "$(cd terraform && terraform output -raw acr_name)"
cd application
./mvnw clean verify
./mvnw -DskipTests package
docker build -t "$ACR_LOGIN_SERVER/bankapp:initial" .
docker push "$ACR_LOGIN_SERVER/bankapp:initial"
```

The Docker image runs as a non-root UID. Database settings are supplied at runtime using environment variables.

## 3. Prepare Kubernetes secret and deploy GitOps controller

Create the database password secret out of band. Do not commit a Kubernetes Secret manifest containing a real value:

```bash
kubectl create namespace webapps
kubectl create secret generic bankapp-db -n webapps \
  --from-literal=mysql-root-password='<STRONG_UNIQUE_PASSWORD>'
```

For production, use Azure Key Vault with the Secrets Store CSI Driver / workload identity rather than manually managed Kubernetes Secrets. The secret must exist before the MySQL StatefulSet and BankApp start.

Install Argo CD using the upstream installation manifest:

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl get pods -n argocd
```

For a quick lab UI session:

```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Open `https://localhost:8080`. Retrieve the initial password only in your terminal:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

Rotate the initial password after first login. Do not paste it into Git or this README.

## 4. Configure GitOps and Argo CD

1. Replace `OWNER/REPOSITORY` in `argocd/bankapp-application.yaml` with the actual GitHub owner/repository.
2. Replace `REPLACE_WITH_ACR_LOGIN_SERVER` in `kubernetes/overlays/azure/kustomization.yaml` with the `acr_login_server` Terraform output.
3. Set `GITOPS_REPO_URL` and `ACR_LOGIN_SERVER` in Jenkins to the real values.
4. Configure repository credentials in Argo CD if the GitHub repository is private.
5. Apply the Application:

```bash
kubectl apply -f argocd/bankapp-application.yaml
argocd app get bankapp
argocd app sync bankapp
```

The Argo CD Application watches `kubernetes/overlays/azure`. Automated sync, pruning, and self-healing are enabled.

## 5. Configure Jenkins CI

Configure the Jenkins tools, plugins, SonarQube server, and credentials listed under Prerequisites. Update the `ACR_LOGIN_SERVER` and `GITOPS_REPO_URL` environment values in `Jenkinsfile` (or move them to Jenkins-managed environment configuration).

The pipeline:
1. Checks out the application repository.
2. Runs Maven compile/test/package verification.
3. Runs Trivy filesystem scanning.
4. Runs SonarQube analysis and waits for the Quality Gate.
5. Builds the container image and scans it with Trivy.
6. Pushes the image to ACR.
7. Optionally publishes the Maven artifact to Nexus when `PUBLISH_TO_NEXUS=true`.
8. Clones the GitOps repository, updates the Kustomize image tag, commits, and pushes the change.

Use a unique image tag such as the Git commit SHA rather than `latest` for repeatable releases. The sample parameter defaults to `latest` only for convenience. Restrict the ACR push identity to the required registry and avoid using an Azure subscription Owner credential in Jenkins.

### Nexus publishing

The original POM contained a hardcoded public IP address for Nexus. That endpoint has been removed. The POM now reads the repository base URL from `NEXUS_URL`. Configure Maven `settings.xml` in Jenkins with a `<server><id>nexus</id>...</server>` entry and store the Nexus credentials in Jenkins. Nexus publishing is optional; it is not required for the ACR/Argo CD deployment path.

## 6. Verify deployment

```bash
kubectl get pods -n webapps
kubectl get pvc -n webapps
kubectl get svc -n webapps
kubectl rollout status deployment/bankapp -n webapps
kubectl logs statefulset/mysql -n webapps
kubectl logs deployment/bankapp -n webapps
argocd app get bankapp
```

Get the public IP allocated to the `bankapp-service`:

```bash
kubectl get svc bankapp-service -n webapps
```

For DNS, create a DNS record only after the service or ingress endpoint exists. The original guide describes GoDaddy DNS; for a subdomain, use a CNAME to the actual Azure DNS name if one is provided. Do not guess an IP or hostname.

## Security and operational notes

- The original manifests contained the literal MySQL password a hardcoded demo password; it has been removed from committed runtime configuration and replaced with a Kubernetes Secret reference.
- The original AWS node security group allowed all inbound traffic from `0.0.0.0/0`; that rule is not carried forward. AKS networking is managed through Azure networking and Kubernetes Services.
- ACR admin access is disabled. AKS pulls images through its kubelet managed identity.
- The app image runs as non-root; resource requests/limits and HTTP probes are defined.
- MySQL uses a StatefulSet and persistent managed-csi volume. This is a single-replica demo database, not a highly available production database.
- The source application disables CSRF in its Spring Security configuration. That behavior has not been silently changed because it affects web form behavior; review and enable appropriate CSRF protection before production.
- The source app uses Hibernate `ddl-auto=update`; use reviewed schema migrations (e.g. Flyway) for production.
- The sample banking application is educational. It is not production-ready for real financial transactions without security, transactionality, audit, resilience, and compliance work.

## Cost and cleanup

AKS, its node VMs, public load balancer, disks, ACR, and Log Analytics can incur charges. The sample uses a two-node system pool and Basic ACR, but actual pricing depends on region, VM SKU, disk size, traffic, and retention. Stop/delete lab resources when not in use.

```bash
cd terraform
terraform destroy
```

Terraform destroy removes the provisioned Azure infrastructure, including AKS and the ACR. Export any data you need before destroying the cluster. MySQL data stored on AKS disks should be treated as disposable for this lab unless separately backed up.

## Validation status

Validation is reported honestly in `docs/validation-report.md`. No Azure resources are created by this repository-generation process, and no GitHub push is claimed until the destination repository is provided and the commit is verified.
