module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.1.3"

  name               = "myapp-eks-cluster"
  kubernetes_version = "1.33"

  subnet_ids = module.myapp-vpc.private_subnets
  vpc_id     = module.myapp-vpc.vpc_id

  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = true

  addons = {
    coredns = {}
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
    }
  }

  node_security_group_additional_rules = {
    ingress_self_http = {
      description = "Allow node-to-node HTTP traffic"
      protocol    = "tcp"
      from_port   = 80
      to_port     = 80
      type        = "ingress"
      self        = true
    }
  }

  eks_managed_node_groups = {
    dev = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["t2.small"]

      min_size     = 1
      max_size     = 3
      desired_size = 3

    }
  }

  tags = {
    environment = "development"
    application = "myapp"
  }

}
