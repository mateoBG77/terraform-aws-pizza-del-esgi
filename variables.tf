
variable "project" {
  description = "Nom court du projet et prefixe des ressources."
  type        = string
  default     = "pizza-del-esgi"
}

variable "environment" {
  description = "Environnement cible : dev ou prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment doit valoir dev ou prod."
  }
}

variable "secret_parameter_name" {
  description = "Chemin du secret SecureString dans AWS Parameter Store."
  type        = string

  validation {
    condition = (
      startswith(var.secret_parameter_name, "/") &&
      length(trimspace(var.secret_parameter_name)) > 1
    )
    error_message = "Le chemin SSM doit commencer par / et ne pas etre vide."
  }
}

variable "vpc_id" {
  description = "Identifiant du VPC dans lequel creer les ressources."
  type        = string
}

variable "subnet_ids" {
  description = "Identifiants d'au moins deux subnets publics."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Il faut au moins deux subnets dans deux zones de disponibilite."
  }
}

variable "ami_id" {
  description = "Identifiant de l'AMI Ubuntu ou Debian utilisee par les instances web."
  type        = string
}

variable "instance_type" {
  description = "Type des instances EC2."
  type        = string
  default     = "t3.micro"
}

variable "instance_profile_name" {
  description = "Nom du profil IAM existant utilise par les instances EC2."
  type        = string
  default     = "LabInstanceProfile"
}

variable "min_size" {
  description = "Nombre minimal d'instances dans l'Auto Scaling Group."
  type        = number
  default     = 2

  validation {
    condition     = var.min_size >= 2
    error_message = "Le nombre minimal d'instances doit etre au moins egal a 2."
  }
}

variable "max_size" {
  description = "Nombre maximal d'instances dans l'Auto Scaling Group."
  type        = number
  default     = 4

  validation {
    condition     = var.max_size >= var.min_size
    error_message = "max_size doit etre superieur ou egal a min_size."
  }
}
