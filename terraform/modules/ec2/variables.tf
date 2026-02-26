variable "name"             { type = string }
variable "vpc_id"           { type = string }
variable "private_subnets"  { type = list(string) }
variable "alb_sg_id"        { type = string }
variable "target_group_arn" { type = string }
variable "instance_type"    { type = string; default = "t3.medium" }
variable "ami_id"           { type = string }
variable "min_size"         { type = number; default = 2 }
variable "max_size"         { type = number; default = 6 }
variable "desired_capacity" { type = number; default = 2 }
