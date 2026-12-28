resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "maor-gym-nodes"
  node_role_arn   = aws_iam_role.eks_nodes.arn

  subnet_ids = [
    aws_subnet.public_a.id,
    aws_subnet.public_b.id
  ]

  # Two nodes with 2 vCPUs each fit the 5 vCPU limit of a new AWS account.
  # Smaller types cannot hold all the pods: a t3.small node runs at most 11.
  instance_types = ["c7i-flex.large"]
  disk_size      = 20

  scaling_config {
    desired_size = 2
    min_size     = 2
    max_size     = 2
  }

  # The routes must exist first, because nodes join the cluster over the internet gateway.
  depends_on = [
    aws_iam_role_policy_attachment.eks_nodes,
    aws_route_table_association.public_a,
    aws_route_table_association.public_b
  ]
}
