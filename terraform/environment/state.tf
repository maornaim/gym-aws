terraform {
  backend "s3" {
    bucket       = "maor-gym-tfstate-570392547683"
    key          = "environment/terraform.tfstate"
    region       = "il-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
