# Containerized Nginx application on private EC2

**Demo status:** The live AWS deployment was tested and destroyed on 2026-12-24. The ALB URL in the evidence file is no longer live. The project ECR repository, budget, and dedicated deployer IAM user were also removed. Configure a current AWS profile before repeating the deployment.

A small web app built in a multi-stage Docker image and served by unprivileged Nginx. Terraform creates an internet-facing Application Load Balancer (ALB) and an Auto Scaling group of two Ubuntu EC2 instances in private subnets. The instances have no public IPs and accept port 8080 only from the ALB security group.

This is a hands-on portfolio project. The sample app, infrastructure, release workflow, monitoring, failure checks, rollback, and cleanup are all included. The demo uses the ALB's HTTP URL because no domain or certificate is available. Add an ACM certificate and domain before describing it as an HTTPS deployment.

## Architecture

```mermaid
flowchart LR
    visitor[Browser] -->|HTTP 80| alb[Application Load Balancer]
    subgraph vpc[VPC: two availability zones]
      alb -->|HTTP 8080| ec2a[Private EC2 A]
      alb -->|HTTP 8080| ec2b[Private EC2 B]
      ec2a --> nat[NAT gateway]
      ec2b --> nat
    end
    nat --> ecr[Amazon ECR]
    nat --> ssm[Systems Manager]
    actions[GitHub Actions] -->|OIDC temporary credentials| ecr
    actions -->|image URI + rolling refresh| ssm
```

The ALB distributes traffic and checks `/healthz`. Auto Scaling replaces unhealthy instances and can expand from two to three on sustained CPU load. An immutable ECR tag identifies each release. GitHub Actions uses an AWS OIDC role, so it does not store long-lived AWS keys.

## What to show in an interview

- Explain why the app hosts are private: no public IP, no SSH ingress, and an app security group that only allows the ALB security group.
- Show the multi-stage Dockerfile, unprivileged Nginx on port 8080, and a local `/healthz` check.
- Show two healthy ALB targets in different availability zones, then explain how Auto Scaling replaces a failed target.
- Show the release workflow, immutable ECR tags, Systems Manager image parameter, rolling instance refresh, and rollback to an earlier tag.
- Show the CloudWatch dashboard and the Terraform destroy commands. Distinguish a successful local test from a successful AWS deployment if live resources have been removed.

## Prerequisites

- AWS account with permission to create VPC, NAT gateway, ALB, EC2, IAM, ECR, Systems Manager, CloudWatch, SNS, and Auto Scaling resources.
- AWS CLI v2, Terraform >= 1.5, Docker, and Node.js >= 20.
- AWS CLI profile for the account. This project was tested with `webapp-deployer` in `us-east-1`.
- A monthly AWS Budget and billing alerts. This account's project budget is `$10`, with 50% and 80% email notifications. A budget is an alert, not a spending cap. Verify credits and current prices in your own account.

**Cost:** NAT gateway, ALB, EC2, public IPv4, storage, and data transfer can incur charges while running. A two-instance short demo may be several USD per day before credits; check the AWS pricing calculator for your region and usage. Run the cleanup section when finished. An AWS Free plan can restrict some resources. Do not upgrade a free account simply to complete this demo without reviewing the billing impact.

## Deploy from PowerShell

The commands below assume you are in the repository root. Keep both Terraform state files until after destroy. State may contain sensitive data; `.gitignore` excludes it.

```powershell
$env:AWS_PROFILE = 'webapp-deployer'
$env:AWS_REGION = 'us-east-1'
aws sts get-caller-identity --query '{Account:Account,Arn:Arn}'
npm test
docker build --build-arg APP_VERSION=initial -t northstar-web:initial .

terraform -chdir=infra/registry init
terraform -chdir=infra/registry plan -out=registry.tfplan
terraform -chdir=infra/registry apply registry.tfplan
$repo = terraform -chdir=infra/registry output -raw repository_url
$registry = $repo.Split('/')[0]
aws ecr get-login-password | docker login --username AWS --password-stdin $registry
docker tag northstar-web:initial "${repo}:initial"
docker push "${repo}:initial"

terraform -chdir=infra/platform init
terraform -chdir=infra/platform plan -var="image_uri=${repo}:initial" -var='alert_email=YOUR_EMAIL' -out=platform.tfplan
terraform -chdir=infra/platform apply platform.tfplan
terraform -chdir=infra/platform output application_url
```

Replace `YOUR_EMAIL` with your own address, then confirm the SNS subscription email to receive CloudWatch alarms. The budget email notifications are separate. Terraform may take 15–25 minutes while Ubuntu boots, installs Docker/AWS CLI, pulls the image, and passes ALB health checks. Avoid starting a GitHub release until the first Terraform apply completes.

## Validate the live deployment

```powershell
$url = terraform -chdir=infra/platform output -raw application_url
$targetGroup = terraform -chdir=infra/platform output -raw target_group_arn
$asg = terraform -chdir=infra/platform output -raw autoscaling_group_name
Invoke-WebRequest "$url/healthz" -UseBasicParsing | Select-Object StatusCode,Content
aws elbv2 describe-target-health --target-group-arn $targetGroup --query 'TargetHealthDescriptions[*].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output table
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --query 'AutoScalingGroups[0].Instances[*].[InstanceId,LifecycleState,HealthStatus]' --output table
```

Both targets should be `healthy`. Use `aws ec2 describe-instances` to verify that each Auto Scaling instance has `PublicIpAddress` unset. Inspect the app security group to confirm its only inbound rule uses the ALB security group, not `0.0.0.0/0`. See [operations](docs/operations.md) for failure drills and rollback.

## CI/CD

Push this repository to `pavankalyan-22/aws-project` on `main` while the infrastructure is up. A push that changes app or workflow files runs tests, builds a SHA-tagged image, pushes it to ECR, updates the Systems Manager image parameter, and starts a rolling instance refresh. The workflow assumes `arn:aws:iam::512006802903:role/northstar-ec2-github-deploy`. If you reuse this code in another AWS account, change that ARN and `github_repository` before deploying.

The workflow's **Run workflow** button accepts an existing image tag for a rollback. Release operations are limited to the named ECR repository, SSM parameter, and Auto Scaling group by the GitHub IAM role. This repository uses GitHub's immutable OIDC subject format (`owner@ID/repo@ID`), so update `github_owner_id` and `github_repo_id` if you use a different repository. See [operations](docs/operations.md) for the CLI rollback path.

## Tear down

Run the destroy commands from [operations](docs/operations.md), using the *same* Terraform state files used to apply. The registry has `force_delete = true`, so destroying it also removes images. Verify the ALB, NAT gateway, instances, ECR repository, and CloudWatch resources are gone. The separate account budget and CLI IAM user are intentionally outside these Terraform modules and need separate cleanup if no longer needed.

## Repository map

| Path | Purpose |
| --- | --- |
| `src/`, `scripts/build.mjs`, `nginx.conf`, `Dockerfile` | Sample site and container image |
| `infra/registry/` | ECR repository; apply first, destroy last |
| `infra/platform/` | Network, ALB, EC2, Auto Scaling, IAM, alarms, dashboard |
| `.github/workflows/release.yml` | Test, publish, rolling deployment, manual tag rollback |
| `scripts/deploy.sh` | Release orchestration with parameter restoration on failure |
| `docs/operations.md` | Verification, failure drills, rollback, teardown |
| `docs/deployment-evidence.md` | Results observed during the live AWS test |

## Limits and next improvements

The ALB endpoint uses HTTP until you supply a domain and ACM certificate. One NAT gateway saves demo cost but is a single point of failure for outbound bootstrap in the other zone; set `nat_gateway_count=2` for zone resilience. The demo uses local Terraform state for ease of teardown. For a team, move state to an encrypted S3 backend with locking and restricted access. Container image scanning is enabled, but review findings and pin base images by digest for a production release process.
