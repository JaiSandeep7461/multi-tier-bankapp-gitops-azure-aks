# Jenkins configuration checklist

## Tools and plugins

Configure Jenkins tools with these exact names or update the Jenkinsfile:
- Maven: `maven3`
- JDK: `jdk17`
- Sonar Scanner: `sonar-scanner`

Install Pipeline, Git, Credentials Binding, SonarQube Scanner, Docker Pipeline, Workspace Cleanup, Pipeline Maven Integration, Config File Provider, and Pipeline Stage View.

Register SonarQube server name `sonar` in Jenkins. Configure a webhook from SonarQube to Jenkins for the Quality Gate callback.

## Credentials

| Jenkins credential ID | Kind | Purpose |
|---|---|---|
| `acr-credentials` | Username/password | ACR image push; use a scoped registry identity |
| `github-gitops` | Username/password or supported Git credential | Push image tag update to GitOps repository |
| `global-settings` | Config File Provider Maven settings file | Optional Nexus deploy; Maven `<server><id>nexus</id>` must match the POM |

Set `NEXUS_URL` only if optional Nexus publishing is enabled. Configure Nexus server credentials in the Maven settings file; do not add them to the Jenkinsfile.

## Environment

Update these Jenkinsfile values (or move them into centrally managed Jenkins environment variables):
- `ACR_LOGIN_SERVER`: exact `terraform output -raw acr_login_server`
- `GITOPS_REPO_URL`: HTTPS or SSH URL of the GitOps repository
- `GITOPS_BRANCH`: branch Argo CD tracks

The Jenkins agent must have Docker Engine access and `trivy`, `kustomize`, `git`, and the Sonar scanner available. Do not expose the Docker socket to untrusted builds.

## Pipeline behavior

The pipeline checks out the application repository, builds/tests it, runs Trivy and SonarQube, pushes the image to ACR, then clones the GitOps repository and commits the updated image reference. It never uses `kubectl` to deploy to AKS.
