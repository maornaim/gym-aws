resource "aws_db_subnet_group" "main" {
  name = "maor-gym-db-subnets"

  subnet_ids = [
    aws_subnet.public_a.id,
    aws_subnet.public_b.id
  ]
}

resource "aws_security_group" "rds" {
  name        = "maor-gym-rds-sg"
  description = "Allow PostgreSQL only from the EKS cluster"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "PostgreSQL from the EKS cluster"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"

    security_groups = [
      aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
    ]
  }

  tags = {
    Name = "maor-gym-rds-sg"
  }
}

resource "aws_db_instance" "postgres" {
  identifier = "maor-gym-postgres"

  engine = "postgres"
  # The same major version as the postgres:16 image that runs the tests and the backups.
  engine_version = "16"
  instance_class = "db.t4g.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "gym"
  username = "postgres"

  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  publicly_accessible = false
  multi_az            = false

  backup_retention_period = 1

  # AWS refuses to delete the database while this is on, also when a change here would replace it.
  # manage.sh -a stop saves a dump to S3 and only then turns it off.
  deletion_protection = true
  skip_final_snapshot = true
}
