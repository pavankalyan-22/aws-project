# Operations, rollback, and cleanup

Run these commands in PowerShell from the repository root with the AWS profile and region used for deployment.

```powershell
$env:AWS_PROFILE = 'webapp-deployer'
$env:AWS_REGION = 'us-east-1'
$url = terraform -chdir=infra/platform output -raw application_url
$tg = terraform -chdir=infra/platform output -raw target_group_arn
$asg = terraform -chdir=infra/platform output -raw autoscaling_group_name
$parameter = terraform -chdir=infra/platform output -raw image_parameter_name
```

## Health and security checks

```powershell
Invoke-WebRequest "$url/healthz" -UseBasicParsing | Select-Object StatusCode,Content
aws elbv2 describe-target-health --target-group-arn $tg --output table
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --output table
aws ssm get-parameter --name $parameter --query Parameter.Value --output text
```

Use the AWS Console or `aws cloudwatch get-dashboard --dashboard-name northstar-ec2-operations` to inspect request, target health, and Auto Scaling metrics. CloudWatch alarm email requires confirming the SNS subscription. Budget alerts are configured separately.

To verify there is no public app host, get the two instance IDs from the Auto Scaling group and inspect them:

```powershell
$ids = aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --query 'AutoScalingGroups[0].Instances[*].InstanceId' --output text
aws ec2 describe-instances --instance-ids $ids.Split() --query 'Reservations[*].Instances[*].[InstanceId,PrivateIpAddress,PublicIpAddress]' --output table
```

The `PublicIpAddress` column should be `None`. The app security group allows inbound TCP 8080 only from the ALB security group; no SSH rule is created. Use Systems Manager Session Manager for authorized host inspection if needed.

## Failure drill: one unhealthy instance

Record the two target IDs and application response, then terminate one Auto Scaling instance to demonstrate replacement. This is an intentional, temporary service disruption test; the second instance should continue serving requests.

```powershell
aws elbv2 describe-target-health --target-group-arn $tg --query 'TargetHealthDescriptions[*].[Target.Id,TargetHealth.State]' --output table
aws autoscaling terminate-instance-in-auto-scaling-group --instance-id INSTANCE_ID --no-should-decrement-desired-capacity
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names $asg --query 'AutoScalingGroups[0].Instances[*].[InstanceId,LifecycleState,HealthStatus]' --output table
aws elbv2 describe-target-health --target-group-arn $tg --query 'TargetHealthDescriptions[*].[Target.Id,TargetHealth.State]' --output table
```

Replace `INSTANCE_ID` with one of the group members. Wait for a replacement instance and two healthy targets. Do not terminate both at once. If targets stay unhealthy, inspect the instance's `/var/log/cloud-init-output.log`, `systemctl status northstar-web`, and `journalctl -u northstar-web` through Session Manager.

## Roll back a release

Every image tag is immutable. To choose a previous version, list ECR tags:

```powershell
aws ecr describe-images --repository-name northstar-ec2 --query 'sort_by(imageDetails,& imagePushedAt)[*].[imageTags[0],imagePushedAt]' --output table
```

Use **GitHub Actions → Test, publish, and release → Run workflow**, entering the previous tag in `existing_image_tag`. The workflow updates the image parameter and rolls instances. You can also run the same release script from Bash with AWS credentials:

```bash
AWS_REGION=us-east-1 bash scripts/deploy.sh \
  'ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/northstar-ec2:PREVIOUS_TAG' \
  'northstar-ec2-asg' '/northstar-ec2/image-uri'
```

On Windows, Git Bash converts arguments beginning with `/` into Windows paths before passing them to the Windows AWS CLI. Run it from PowerShell with `MSYS_NO_PATHCONV=1`:

```powershell
$env:AWS_PROFILE = 'webapp-deployer'
$env:AWS_REGION = 'us-east-1'
$env:MSYS_NO_PATHCONV = '1'
& 'C:\Program Files\Git\bin\bash.exe' scripts/deploy.sh `
  'ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/northstar-ec2:PREVIOUS_TAG' `
  'northstar-ec2-asg' '/northstar-ec2/image-uri'
```

`deploy.sh` records the previous URI and restores the parameter if the new refresh fails. A failed or timed-out refresh still needs inspection; ensure a recovery refresh completes and both targets become healthy. The previous image remains in ECR unless the lifecycle policy expires it.

For a manual emergency rollback when GitHub Actions is unavailable:

```powershell
$oldUri = 'ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/northstar-ec2:PREVIOUS_TAG'
aws ssm put-parameter --name $parameter --type String --value $oldUri --overwrite
aws autoscaling start-instance-refresh --auto-scaling-group-name $asg --strategy Rolling --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":180,"SkipMatching":false}'
```

Wait until `aws autoscaling describe-instance-refreshes --auto-scaling-group-name $asg` reports `Successful`, then repeat the health checks. If another refresh is in progress, cancel it first and wait for it to stop before starting the rollback.

## Destroy and verify

Save any screenshots or notes first. Destroy the platform before ECR. Use the exact same local state used for `apply`; without it Terraform cannot reliably remove the resources. Terraform will delete the ALB, NAT gateway and Elastic IP, instances and volumes, VPC resources, alarms, dashboard, OIDC role/provider, and SNS topic. The ECR module deletes the repository and images. Budget and CLI IAM user were created outside Terraform.

```powershell
terraform -chdir=infra/platform plan -destroy -var='image_uri=ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/northstar-ec2:initial' -var='alert_email=YOUR_EMAIL' -out=platform-destroy.tfplan
terraform -chdir=infra/platform apply platform-destroy.tfplan
terraform -chdir=infra/registry plan -destroy -out=registry-destroy.tfplan
terraform -chdir=infra/registry apply registry-destroy.tfplan
```

`image_uri` only satisfies Terraform input validation during destroy; use the same value you used for deployment if you know it. Replace placeholders before running. If a destroy step fails, address the reported dependency or permission issue and rerun it; do not discard the state file.

Verify important billable resources are absent:

```powershell
aws elbv2 describe-load-balancers --names northstar-ec2-alb
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names northstar-ec2-asg
aws ec2 describe-nat-gateways --filter Name=tag:Name,Values=northstar-ec2-nat-1
aws ecr describe-repositories --repository-names northstar-ec2
```

`LoadBalancerNotFound`, `RepositoryNotFoundException`, and empty Auto Scaling/NAT results are expected after cleanup. NAT gateway deletion can take several minutes. Review Billing and Cost Management afterward because charges can appear later.

The AWS Budget `northstar-ec2-demo-10-usd` and dedicated IAM user `webapp-project-deployer` are separate account setup. Keep the budget if you want ongoing alerts. When the demo is finished and no other work uses that user, delete its access key, detach its policy, and delete the user. Never put the key or Terraform state in GitHub. Secure the account root user with MFA.
