resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "maor-gym-nodes"
  node_role_arn   = aws_iam_role.eks_nodes.arn

  subnet_ids = [
    aws_subnet.public_a.id,
    aws_subnet.public_b.id
  ]

  instance_types = ["t3.small"]
  disk_size      = 20

  scaling_config {
    desired_size = 3
    min_size     = 3
    max_size     = 3
  }

  # The routes must exist first, because nodes join the cluster over the internet gateway.
  depends_on = [
    aws_iam_role_policy_attachment.eks_nodes,
    aws_route_table_association.public_a,
    aws_route_table_association.public_b
  ]
}
