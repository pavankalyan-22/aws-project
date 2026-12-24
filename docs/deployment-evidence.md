# Deployment evidence

Observed in `us-east-1` on 2026-12-22 and 2026-12-23 in AWS account `512006802903`. These are recorded CLI results, not a promise that the live resources will remain available after teardown.

| Check | Observed result |
| --- | --- |
| `npm test` | 1 test passed |
| Local `docker build`, `/healthz`, and `/` | Image built; both endpoints returned HTTP 200 |
| `terraform validate` | Registry and platform configurations valid |
| Registry Terraform apply | 2 resources added: immutable ECR repository and lifecycle policy |
| ECR image | `northstar-ec2:initial` pushed and resolved to a SHA-256 digest |
| Platform Terraform apply | VPC, private subnets, NAT, ALB, Auto Scaling group, IAM, monitoring, and OIDC role created |
| Public application URL | `http://northstar-ec2-alb-1931053568.us-east-1.elb.amazonaws.com` returned HTTP 200 for `/` and `/healthz` |
| Target health | Two `healthy` ALB targets in separate availability zones |
| App host exposure | Both running instances had `PublicIpAddress = None`; port 8080 ingress referenced only the ALB security group |
| Failure drill | Terminated one Auto Scaling instance without decreasing desired capacity. ALB `/healthz` stayed HTTP 200, and Auto Scaling launched a replacement. Both targets returned to `healthy`. |
| GitHub Actions release | [Run 3](https://github.com/pavankalyan-22/aws-project/actions/runs/51160207083) passed tests, exchanged GitHub OIDC for temporary AWS credentials, pushed a SHA-tagged image, and completed a rolling instance refresh. The ALB served version `df34d9bf0c00`. |
| Rollback | Ran `scripts/deploy.sh` for the immutable `initial` tag. The refresh finished `Successful` at 100%, both targets were `healthy`, six sampled ALB responses reported version `initial`, and `/healthz` returned HTTP 200. |
| Cleanup | Platform Terraform reported 40 resources destroyed; registry Terraform reported 2 destroyed. The project budget was deleted, the deployer access key was revoked, the IAM user was deleted, and the two service-linked roles created for Auto Scaling and Elastic Load Balancing were deleted. A final CLI audit found no project-tagged resources, active project instances or volumes, ALB, target group, launch template, VPC, NAT gateway, Elastic IP, ECR repository, CloudWatch alarms or dashboard, SSM parameter, SNS topic, or project IAM role. |

The first Terraform platform apply hit a transient AWS service-linked role propagation error while Auto Scaling validated the load balancer. AWS retried and launched the instances. After confirming the service role trust and live group, Terraform's taint flag was cleared; the follow-up plan added the three remaining resources with no replacement. Initial target health was temporarily `unhealthy` while cloud-init installed Docker and AWS CLI and pulled the image. The instance logs showed cloud-init completed and the container started; both targets then became healthy.

Two early GitHub runs failed during integration testing and were fixed: the new repository's OIDC token uses immutable owner and repository IDs, and Docker's ECR manifest check required `ecr:BatchGetImage`. The final run above passed. On Windows, Git Bash required `MSYS_NO_PATHCONV=1` when invoking the Windows AWS CLI with an SSM parameter name beginning with `/`; the rollback instructions include that setting.

The URL uses HTTP because the project has no domain or ACM certificate. Do not describe this demonstration as an HTTPS deployment. The deployment includes a single NAT gateway, which is a cost-saving tradeoff for this short demo.

The live URL above is now offline following the teardown. Terraform state files were kept locally for the demonstration and were not committed to GitHub. Other pre-existing account defaults and AWS service roles unrelated to this project were left intact.
