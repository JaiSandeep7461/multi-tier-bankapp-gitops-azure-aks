pipeline {
    agent any

    parameters {
        string(name: 'DOCKER_TAG', defaultValue: 'latest', description: 'Prefer an immutable Git commit SHA')
        booleanParam(name: 'PUBLISH_TO_NEXUS', defaultValue: false, description: 'Publish the Maven artifact to Nexus')
    }

    tools {
        maven 'maven3'
    }

    environment {
        SCANNER_HOME      = tool 'sonar-scanner'
        ACR_LOGIN_SERVER  = 'REPLACE_WITH_ACR_LOGIN_SERVER'
        GITOPS_REPO_URL   = 'REPLACE_WITH_GITOPS_REPOSITORY_URL'
        GITOPS_BRANCH     = 'main'
        SONAR_PROJECT_KEY = 'multi-tier-bankapp'
    }

    stages {
        stage('Clean Workspace') {
            steps {
                cleanWs()
            }
        }

        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Compile and Unit Test') {
            steps {
                dir('application') {
                    sh 'mvn -B clean verify'
                }
            }
        }

        stage('Trivy Filesystem Scan') {
            steps {
                sh 'trivy fs --exit-code 1 --severity HIGH,CRITICAL .'
            }
        }

        stage('SonarQube Analysis') {
            steps {
                withSonarQubeEnv('sonar') {
                    dir('application') {
                        sh '''
                            ${SCANNER_HOME}/bin/sonar-scanner                               -Dsonar.projectKey=${SONAR_PROJECT_KEY}                               -Dsonar.sources=src/main                               -Dsonar.java.binaries=target/classes
                        '''
                    }
                }
            }
        }

        stage('Quality Gate') {
            steps {
                timeout(time: 10, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Build and Push to ACR') {
            steps {
                dir('application') {
                    withCredentials([usernamePassword(credentialsId: 'acr-credentials', usernameVariable: 'ACR_USERNAME', passwordVariable: 'ACR_PASSWORD')]) {
                        sh '''
                            mvn -B -DskipTests package
                            echo "$ACR_PASSWORD" | docker login "$ACR_LOGIN_SERVER"                               --username "$ACR_USERNAME" --password-stdin
                            docker build -t "$ACR_LOGIN_SERVER/bankapp:${DOCKER_TAG}" .
                            trivy image --exit-code 1 --severity HIGH,CRITICAL "$ACR_LOGIN_SERVER/bankapp:${DOCKER_TAG}"
                            docker push "$ACR_LOGIN_SERVER/bankapp:${DOCKER_TAG}"
                            docker logout "$ACR_LOGIN_SERVER"
                        '''
                    }
                }
            }
        }

        stage('Publish to Nexus (Optional)') {
            when {
                expression { return params.PUBLISH_TO_NEXUS }
            }
            steps {
                withMaven(globalMavenSettingsConfig: 'global-settings', jdk: 'jdk17', maven: 'maven3') {
                    dir('application') {
                        sh 'test -n "$NEXUS_URL" && mvn -B deploy'
                    }
                }
            }
        }

        stage('Update GitOps Repository') {
            steps {
                dir('gitops-repo') {
                    git branch: "${GITOPS_BRANCH}", credentialsId: 'github-gitops', url: "${GITOPS_REPO_URL}"
                    sh '''
                        cd kubernetes/overlays/azure
                        kustomize edit set image bankapp=${ACR_LOGIN_SERVER}/bankapp:${DOCKER_TAG}
                        git config user.name "Jenkins GitOps"
                        git config user.email "jenkins@users.noreply.github.com"
                        git add kustomization.yaml
                        git diff --cached --quiet || git commit -m "chore(gitops): deploy bankapp ${DOCKER_TAG}"
                        git push origin "${GITOPS_BRANCH}"
                    '''
                }
            }
        }
    }

    post {
        always {
            sh 'docker logout "$ACR_LOGIN_SERVER" || true'
            archiveArtifacts artifacts: 'application/target/*.jar', allowEmptyArchive: true
        }
    }
}
