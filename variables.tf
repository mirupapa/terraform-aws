variable "aws_region" {
  description = "The AWS region to deploy the resources"
  type        = string
  default     = "ap-northeast-1"
}

variable "ami_id" {
  description = "The AMI ID to use for the instance"
  type        = string
  default     = "ami-0d52744d6551d851e"
}