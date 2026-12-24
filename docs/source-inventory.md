# Source inventory and migration decisions

## Archive contents

| Input member | Contents discovered | Disposition |
|---|---|---|
| `EKS-Terraform.zip` | `main.tf`, `variables.tf`, `output.tf`, minimal README; provisions AWS VPC, two public subnets, IGW, route table, security groups, EKS, managed node group, and IAM roles | Replaced with AzureRM Terraform for VNet/subnet, AKS, ACR, Log Analytics, managed identity, Azure RBAC, and ACR pull role |
| `Multi-Tier-BankApp-CI.zip` | Spring Boot 3.3.3 / Java 17 app, Maven wrapper, MySQL/JPA, Spring Security, Thymeleaf UI, Dockerfile, RBAC notes, context-load test | Application source retained; database settings externalized; MySQL driver corrected to current Connector/J coordinates; H2 test profile added; runtime image changed to non-root JRE |
| `Multi-Tier-BankApp-CD.zip` | BankApp Deployment + LoadBalancer Service; MySQL Deployment + ClusterIP Service | Replaced with Kustomize base/overlay, app probes/resources, MySQL StatefulSet, persistent volume, and secret references |
| `GitOps Project Steps & Pipeline.pdf` | GitOps principles; EKS bootstrap; Jenkins, SonarQube, Nexus, Trivy; pipeline script; Argo CD install/app sync; GoDaddy DNS | Used as design source; Jenkins stages preserved, Docker push retargeted to ACR, GitOps image update retained, Argo CD remains pull-based |

## Original architecture findings

- Application: Spring Boot banking demo, Java 17, Spring Data JPA, Spring Security, Thymeleaf.
- Database: MySQL 8, originally deployed as a plain Deployment without persistent storage.
- CI design in the PDF: Jenkins, Maven, Trivy filesystem scan, SonarQube Quality Gate, Nexus artifact publishing, Docker image build/push, then update a separate Kubernetes-manifest repository.
- CD design in the PDF: Argo CD watches Git and reconciles Kubernetes resources.
- Original infrastructure Terraform: AWS EKS with an AWS VPC, public subnets, internet gateway, security groups, IAM cluster role, and node role.
- The source archive does not include an actual Jenkinsfile or Helm chart; the Jenkins pipeline is embedded in the PDF. The new Jenkinsfile is therefore reconstructed from those documented stages, not copied from a source Jenkinsfile.
- The Terraform source does not provision ECR, RDS, CloudWatch, Jenkins, SonarQube, or Nexus. The PDF describes Jenkins/SonarQube/Nexus on an EC2 host, but the supplied Terraform does not create that host.

## Material changes

1. **AKS replaces EKS.** AWS IAM roles are replaced with AKS managed identity and Azure RBAC. ACR pull permission is assigned to the AKS kubelet identity.
2. **ACR replaces the Docker Hub target.** The CI flow still builds and pushes an image, but the destination is the provisioned ACR.
3. **GitOps remains pull-based.** Jenkins writes the image reference to the GitOps repository; Argo CD deploys it. Jenkins does not require Kubernetes admin credentials.
4. **MySQL remains in-cluster for parity with the source exercise.** It is now a StatefulSet with a managed-csi PVC. A production design should use a managed database service and backup/HA architecture.
5. **Secrets are externalized.** The literal a hardcoded demo password values are removed from application and Kubernetes configuration. A namespace-scoped Kubernetes Secret is created as an operator action. Azure Key Vault integration is documented as the production direction.
6. **Unsafe AWS network rules are not translated.** The source node security group allowed all inbound traffic. The Azure target does not reproduce that broad ingress rule.
7. **No unprovided hostnames or credentials are invented.** ACR login server and GitHub repository URL must be supplied after infrastructure/repository creation.

## Gaps / assumptions

- The archive contains multiple project components, not a pre-existing monorepo. The output consolidates them into a single repository layout.
- The GitOps guide's two-repository approach is retained conceptually: Jenkins can point `GITOPS_REPO_URL` at this repository or a separate repository containing the `kubernetes/` and `argocd/` directories.
- Jenkins, SonarQube, and Nexus are not provisioned by the AKS Terraform stack. They remain external CI services; the guide describes hosting them on an Azure VM if a self-managed host is required.
- The original application has no Actuator dependency; HTTP probes use the public `/login` page.
- Database persistence uses Azure Disk CSI through AKS's `managed-csi` StorageClass. This is suitable for a single MySQL pod, not multi-writer database HA.

## Excluded input artifact

The original PDF is not copied into the Git repository because the source documentation repeats a hardcoded demo database credential. Its technical workflow was reviewed and summarized here without republishing that credential.
