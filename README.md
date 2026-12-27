# Gym App on AWS

A workout tracker that I use at the gym, running on Amazon EKS with a private PostgreSQL database on Amazon RDS.

The app started as static pages that kept everything in one phone's browser. This project turns it into a service with a login, a database and access from any device, and builds the path to production around it: tests, Terraform, CI/CD, GitOps, monitoring, backup and restore.

## Architecture

![Architecture diagram](docs/architecture.svg)

A push to `main` runs four steps in GitHub Actions:

1. Integration tests, Terraform validation and ShellCheck.
2. Terraform plan and apply, only when `DEPLOY_ENABLED` is `true`.
3. Docker image build and publish to GHCR.
4. A commit with the new image tag in `kubernetes/app/kustomization.yaml`. Argo CD deploys it.

## The app

| Login | Workout plan | Two devices changed the plan |
|---|---|---|
| <img src="docs/screenshots/login.png" alt="Login page" width="240"> | <img src="docs/screenshots/plan.png" alt="Workout plan with weights and repetitions" width="240"> | <img src="docs/screenshots/conflict.png" alt="Question about which copy of the plan to keep" width="240"> |

## Technology stack

| Area | Technologies |
|---|---|
| Cloud | AWS: VPC, EKS, EC2, RDS, CloudFront, S3, IAM, Secrets Manager |
| Infrastructure | Terraform |
| Application | Python, Flask, PostgreSQL, JavaScript |
| Containers | Docker, GHCR |
| CI/CD | GitHub Actions with OIDC |
| GitOps | Argo CD, Kustomize |
| Monitoring | Prometheus, Grafana, Metrics Server |
| Packaging | Helm |

## Design decisions

**The app works without a connection.** Gyms often have poor reception. Every change is saved in the browser first and sent to the server afterwards. The plan has a version number, so an old copy on one device cannot silently overwrite a newer one. The app asks which copy to keep.

**There is no registration.** This is a personal app on the public internet. The only user is created from the command line, and passwords are stored as hashes.

**The app does not use the RDS master password.** RDS keeps it in Secrets Manager and rotates it. The start script uses it once to create a limited `gym_app` user, and never stores it in the cluster.

**The environment is disposable, the data is not.** EKS and RDS cost money every hour, so the environment is destroyed when it is not needed. `stop` first saves a database dump to S3 and refuses to continue if that fails. `start` restores the latest dump.

**Terraform is split by lifetime.** `bootstrap` holds what must survive `stop`: the state bucket, the backup bucket and the GitHub role. `environment` holds everything that `stop` destroys. `cloudfront` is separate because it needs the load balancer address, which Kubernetes creates.

**GitHub has no AWS keys.** GitHub Actions gets short-lived credentials through OIDC, only from the `main` branch of this repository. The role is limited to `maor-gym-*` clusters, databases and IAM roles, and is explicitly denied access to network and CloudFront resources of my other project in the same account.

**Pushing does not create cost by surprise.** The jobs that change AWS are skipped until the repository variable `DEPLOY_ENABLED` is `true`.

## Repository structure

```text
app/                    Flask server, database code, schema and the browser app
terraform/
  bootstrap/            State bucket, backup bucket, GitHub role. Survives stop
  environment/          VPC, EKS, RDS, IAM. Destroyed by stop
  cloudfront/           HTTPS endpoint
kubernetes/
  app/                  Deployment, Service, HPA, schema job, Grafana dashboard
  argocd/               Argo CD application
  monitoring/           Prometheus and Grafana settings
scripts/
  manage.sh             One entry point for every action
  environment/          Start and stop
  database/             Database role, backup and restore
tests/                  Integration tests, smoke tests and their Docker Compose file
docs/                   Architecture diagram and screenshots
```

## Test on a computer

Needs Docker. Does not use AWS.

```bash
bash scripts/manage.sh -a test
```

To open the app locally:

```bash
docker compose -f tests/compose.test.yml up -d --build --wait
echo 'a-long-local-password' | docker compose -f tests/compose.test.yml exec -T app python manage_db.py set-password maor
```

The app is at http://localhost:5055. Remove it with `docker compose -f tests/compose.test.yml down -v`.

## First deployment

Needs AWS CLI, Terraform, kubectl, Helm, Python 3 and the GitHub CLI. **From step 3 on, these commands create AWS resources, and step 4 creates resources that are billed by the hour.**

1. Create the GitHub repository `maornaim/gym-aws` and push this folder to `main`. GitHub Actions tests the code and publishes the first image.
2. Make the repository and its GHCR package public. Argo CD and the cluster read them without a password.
3. Create the long-lived resources. Terraform asks for the repository ID, which `gh api repos/maornaim/gym-aws --jq .id` prints.

   ```bash
   bash scripts/manage.sh -a bootstrap
   ```

   Keep the file `terraform/bootstrap/terraform.tfstate`. It is not in Git.
4. Get the commit with the image tag and start the environment. The first start asks for the app password.

   ```bash
   git pull
   bash scripts/manage.sh -a start
   bash scripts/manage.sh -a smoke
   ```
5. To let GitHub Actions apply Terraform changes, set the repository variable `DEPLOY_ENABLED` to `true`.

## Daily use

```bash
bash scripts/manage.sh -a start    # Create the environment and restore the data
bash scripts/manage.sh -a smoke    # Test it through CloudFront
bash scripts/manage.sh -a backup   # Save a backup without stopping
bash scripts/manage.sh -a stop     # Save a backup and destroy the environment
```

Before `stop`, set `DEPLOY_ENABLED` to `false`. Otherwise the next push to `main` creates the environment again.

The CloudFront address changes after every `stop` and `start`.

To open Grafana:

```bash
export KUBECONFIG="$HOME/.kube/gym-aws"
kubectl get secret monitoring-grafana -n monitoring -o jsonpath='{.data.admin-password}' | base64 --decode
kubectl port-forward service/monitoring-grafana 3000:80 -n monitoring
```

The dashboard is called "Gym application". It shows traffic, errors, response time, workout saves and failed logins.

## Separation from aws-project

Both projects use the same AWS account and region. This project has its own resource names (`maor-gym-*`), network range, state bucket and kubeconfig file. It only reads one resource of `aws-project`: the GitHub OIDC provider, because an AWS account can hold only one. If `aws-project` is ever removed completely, set `create_github_oidc_provider` to `true` in `terraform/bootstrap`.

## Known limits

- One database instance in one Availability Zone, to keep the cost low.
- `schema.sql` creates missing tables. Changing an existing table needs a migration tool such as Alembic.
- The nodes and the database use public subnets, like in `aws-project`. The database has no public address and accepts connections only from the cluster. Private subnets would need a NAT gateway, which is billed by the hour.
