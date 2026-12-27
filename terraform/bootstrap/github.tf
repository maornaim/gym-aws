# Read only: aws-project owns this provider, and this project never changes it.
data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  github_oidc_provider_arn = one(concat(
    data.aws_iam_openid_connect_provider.github[*].arn,
    aws_iam_openid_connect_provider.github[*].arn
  ))

  region      = "il-central-1"
  role_prefix = "arn:aws:iam::${local.account_id}:role/maor-gym-"
}

resource "aws_iam_role" "github_actions" {
  name = "maor-gym-github-terraform-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Effect = "Allow"

      Principal = {
        Federated = local.github_oidc_provider_arn
      }

      Action = "sts:AssumeRoleWithWebIdentity"

      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:maornaim@141751407/gym-aws@${var.github_repository_id}:ref:refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "github_actions" {
  name = "maor-gym-terraform-permissions"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Sid      = "ManageNetwork"
        Effect   = "Allow"
        Action   = "ec2:*"
        Resource = "*"
      },
      {
        Sid    = "ReadSharedServices"
        Effect = "Allow"

        Action = [
          "eks:DescribeAddonVersions",
          "eks:DescribeClusterVersions",
          "eks:ListClusters",
          "elasticloadbalancing:DescribeLoadBalancers",
          "rds:Describe*",
          "rds:ListTagsForResource"
        ]

        Resource = "*"
      },
      {
        Sid    = "ManageProjectCluster"
        Effect = "Allow"
        Action = "eks:*"

        Resource = [
          "arn:aws:eks:${local.region}:${local.account_id}:cluster/maor-gym-*",
          "arn:aws:eks:${local.region}:${local.account_id}:nodegroup/maor-gym-*",
          "arn:aws:eks:${local.region}:${local.account_id}:access-entry/maor-gym-*"
        ]
      },
      {
        Sid    = "ManageProjectDatabase"
        Effect = "Allow"
        Action = "rds:*"

        Resource = [
          "arn:aws:rds:${local.region}:${local.account_id}:db:maor-gym-*",
          "arn:aws:rds:${local.region}:${local.account_id}:subgrp:maor-gym-*"
        ]
      },
      {
        # RDS creates the master password secret with the permissions of the caller.
        Sid    = "CreateDatabaseMasterSecret"
        Effect = "Allow"

        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:TagResource"
        ]

        Resource = "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!*"
      },
      {
        Sid      = "UseDefaultEncryptionKeys"
        Effect   = "Allow"
        Action   = "kms:DescribeKey"
        Resource = "arn:aws:kms:${local.region}:${local.account_id}:key/*"
      },
      {
        Sid    = "ManageCloudFrontDistribution"
        Effect = "Allow"

        Action = [
          "cloudfront:CreateDistribution",
          "cloudfront:DeleteDistribution",
          "cloudfront:GetCachePolicy",
          "cloudfront:GetDistribution",
          "cloudfront:GetDistributionConfig",
          "cloudfront:GetOriginRequestPolicy",
          "cloudfront:ListCachePolicies",
          "cloudfront:ListDistributions",
          "cloudfront:ListOriginRequestPolicies",
          "cloudfront:ListTagsForResource",
          "cloudfront:TagResource",
          "cloudfront:UntagResource",
          "cloudfront:UpdateDistribution"
        ]

        Resource = "*"
      },
      {
        Sid    = "UseTerraformState"
        Effect = "Allow"

        Action = [
          "s3:DeleteObject",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:PutObject"
        ]

        Resource = [
          aws_s3_bucket.main["state"].arn,
          "${aws_s3_bucket.main["state"].arn}/*"
        ]
      },
      {
        Sid    = "ManageProjectRoles"
        Effect = "Allow"

        Action = [
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:GetRole",
          "iam:ListAttachedRolePolicies",
          "iam:ListInstanceProfilesForRole",
          "iam:ListRolePolicies",
          "iam:PassRole",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:UpdateAssumeRolePolicy"
        ]

        Resource = "${local.role_prefix}eks-*"
      },
      {
        Sid    = "AttachOnlyEksPolicies"
        Effect = "Allow"

        Action = [
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy"
        ]

        Resource = "${local.role_prefix}eks-*"

        Condition = {
          ArnEquals = {
            "iam:PolicyARN" = [
              "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy",
              "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
              "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly",
              "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
            ]
          }
        }
      },
      {
        Sid      = "CreateServiceLinkedRoles"
        Effect   = "Allow"
        Action   = "iam:CreateServiceLinkedRole"
        Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"

        Condition = {
          StringEquals = {
            "iam:AWSServiceName" = [
              "eks.amazonaws.com",
              "eks-nodegroup.amazonaws.com",
              "elasticloadbalancing.amazonaws.com",
              "rds.amazonaws.com"
            ]
          }
        }
      },
      {
        Sid      = "ProtectAwsProjectByName"
        Effect   = "Deny"
        Action   = ["cloudfront:*", "ec2:*"]
        Resource = "*"

        Condition = {
          StringLike = {
            "aws:ResourceTag/Name" = "maor-devops-*"
          }
        }
      },
      {
        Sid      = "ProtectAwsProjectCluster"
        Effect   = "Deny"
        Action   = "ec2:*"
        Resource = "*"

        Condition = {
          StringEquals = {
            "aws:ResourceTag/aws:eks:cluster-name" = "maor-devops-cluster"
          }
        }
      }
    ]
  })
}
