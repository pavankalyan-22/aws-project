variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "northstar-ec2"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project_name))
    error_message = "Use a 3–21 character lowercase project name with letters, digits, and dashes."
  }
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "image_uri" {
  type        = string
  description = "Full immutable ECR image URI, including its unique tag."
  validation {
    condition     = can(regex("^[0-9]+[.]dkr[.]ecr[.][a-z0-9-]+[.]amazonaws[.]com/.+:[a-zA-Z0-9._-]+$", var.image_uri))
    error_message = "Set image_uri to a tagged private ECR image URI."
  }
}

variable "nat_gateway_count" {
  type        = number
  default     = 1
  description = "One NAT saves cost for a short demo; two remove the NAT single point of failure."
  validation {
    condition     = contains([1, 2], var.nat_gateway_count)
    error_message = "nat_gateway_count must be 1 or 2."
  }
}

variable "github_repository" {
  type    = string
  default = "pavankalyan-22/aws-project"
}

variable "github_branch" {
  type    = string
  default = "main"
}

variable "github_owner_id" {
  type        = number
  default     = 142205849
  description = "Immutable GitHub owner ID used in the OIDC subject for this new repository."
}

variable "github_repo_id" {
  type        = number
  default     = 1507653357
  description = "Immutable GitHub repository ID used in the OIDC subject for this new repository."
}

variable "github_oidc_provider_arn" {
  type        = string
  default     = ""
  description = "Set to an existing GitHub OIDC provider ARN; leave empty to create one."
}

variable "certificate_arn" {
  type        = string
  default     = ""
  description = "Optional ACM certificate ARN for HTTPS when you own a domain."
}

variable "alert_email" {
  type        = string
  default     = ""
  description = "Optional email for CloudWatch alarms; subscription must be confirmed."
}
