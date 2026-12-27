terraform {
  backend "s3" {
    bucket       = "maor-gym-tfstate-533267148415"
    key          = "environment/terraform.tfstate"
    region       = "il-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
