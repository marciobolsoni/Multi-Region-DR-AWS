variable "identifier"              { type = string }
variable "engine"                  { type = string; default = "aurora-postgresql" }
variable "engine_version"          { type = string; default = "15.4" }
variable "instance_class"          { type = string; default = "db.r6g.large" }
variable "database_subnets"        { type = list(string) }
variable "db_subnet_group_name"    { type = string; default = "" }
variable "vpc_id"                  { type = string }
variable "app_sg_id"               { type = string }
variable "is_primary"              { type = bool; default = true }
variable "global_cluster_id"       { type = string }
variable "backup_retention_period" { type = number; default = 7 }
variable "deletion_protection"     { type = bool; default = true }
variable "storage_encrypted"       { type = bool; default = true }
