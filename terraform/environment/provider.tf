terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "il-central-1"

  # Stops Terraform if the active credentials belong to another account.
  allowed_account_ids = ["533267148415"]

  default_tags {
    tags = {
      Project = "maor-gym"
    }
  }
}
