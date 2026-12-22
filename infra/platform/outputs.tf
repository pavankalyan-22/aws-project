output "application_url" {
  value = "${var.certificate_arn == "" ? "http" : "https"}://${aws_lb.app.dns_name}"
}

output "load_balancer_dns_name" {
  value = aws_lb.app.dns_name
}

output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}

output "autoscaling_group_name" {
  value = aws_autoscaling_group.app.name
}

output "image_parameter_name" {
  value = aws_ssm_parameter.image.name
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github.arn
}

output "cloudwatch_dashboard_name" {
  value = aws_cloudwatch_dashboard.app.dashboard_name
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}
