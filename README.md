# Provision an EKS Cluster with Terraform and Deploy an Application with Ansible

## Project Overview

This project demonstrates how Terraform and Ansible can be used together to provision a managed Kubernetes environment on AWS and deploy an application to the cluster.

Terraform is responsible for provisioning the AWS networking infrastructure and Amazon EKS cluster, while Ansible interacts with the Kubernetes API to deploy the application into a dedicated namespace.

The EKS-specific Terraform implementation is maintained in the `eks/` directory, while the Ansible deployment files are maintained in the `deploy-to-eks-cluster/` directory.

The project was implemented and tested using a three-node Amazon EKS managed node group. An NGINX application with three replicas is deployed through Ansible and exposed externally using a Kubernetes `LoadBalancer` Service.

### Why Terraform Was Important in This Project

An important part of this project was seeing the practical value of Infrastructure as Code and reusable infrastructure.

The Terraform EKS configuration had already been created during previous Terraform work. Instead of manually rebuilding an EKS environment specifically for the Ansible deployment project, I was able to reuse the existing Terraform code to provision the cluster again.

With the infrastructure already defined as code, recreating the environment mainly involved initializing Terraform, reviewing the execution plan, and applying the configuration:

```bash
terraform init
terraform plan
terraform apply
```

Terraform then recreated the required VPC networking, public and private subnets, NAT Gateway, EKS cluster, managed worker nodes, cluster add-ons, and associated infrastructure in a consistent and repeatable way.

This demonstrated one of the major benefits of Infrastructure as Code: infrastructure definitions can be version-controlled, reused, modified, destroyed, and recreated when needed instead of manually rebuilding cloud resources through the AWS Console.

It also demonstrated how Terraform and Ansible complement each other. Terraform provides the Kubernetes infrastructure, while Ansible uses the provisioned cluster as its target platform and automates application deployment.

---

## Architecture

```text
                    AWS
                     |
                  Terraform
                     |
          +----------+----------+
          |                     |
         VPC                   EKS
          |                     |
 Public / Private         Managed Node Group
     Subnets                    |
                          3 Worker Nodes
                                |
                         Kubernetes Cluster
                                ^
                                |
                             Ansible
                                |
                         localhost / WSL
                                |
                         my-app Namespace
                                |
                       NGINX Deployment
                         (3 replicas)
                                |
                       LoadBalancer Service
                                |
                             AWS ELB
                                |
                          External Client
```

---

## Repository Structure

```text
.
├── .gitignore
├── deploy-to-eks-cluster/
│   ├── ansible.cfg
│   ├── deploy-to-k8s.yaml
│   ├── hosts
│   └── nginx-deployment.yaml
├── eks/
│   ├── eks-cluster.tf
│   ├── provider.tf
│   └── vpc.tf
├── entry-script.sh
├── main.tf
├── output.tf
└── variables.tf
```

The files under `eks/` contain the Terraform configuration used for the EKS portion of this project.

The files under `deploy-to-eks-cluster/` contain the Ansible configuration, playbook, inventory, and Kubernetes manifest used to deploy the application to the EKS cluster.

The root-level Terraform files are from earlier Terraform work in the repository and are separate from the EKS root module used for this implementation.

---

## Technologies Used

- AWS
- Amazon EKS
- Terraform
- Ansible
- Kubernetes
- AWS VPC
- AWS Elastic Load Balancing
- AWS CLI
- kubectl
- Python
- Python Kubernetes client (`kubernetes`)
- PyYAML (`yaml`)
- `jsonpatch`
- Ansible `kubernetes.core` collection
- WSL

---

## Part 1 - Provision the EKS Cluster with Terraform

## AWS Provider

The project uses the HashiCorp AWS provider:

```hcl
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
```

The AWS region used for the project is:

```text
us-east-2
```

---

## VPC Infrastructure

The EKS cluster is deployed into a dedicated VPC created using the Terraform AWS VPC module.

The VPC configuration includes:

- Public subnets
- Private subnets
- Multiple Availability Zones
- NAT Gateway
- DNS hostnames
- Kubernetes subnet tags

The EKS worker nodes are deployed into the private subnets.

Public subnets are tagged so Kubernetes can discover them when provisioning an external Elastic Load Balancer:

```hcl
public_subnet_tags = {
  "kubernetes.io/cluster/myapp-eks-cluster" = "shared"
  "kubernetes.io/role/elb"                  = "1"
}
```

Private subnets are tagged for internal Kubernetes load balancers:

```hcl
private_subnet_tags = {
  "kubernetes.io/cluster/myapp-eks-cluster" = "shared"
  "kubernetes.io/role/internal-elb"         = "1"
}
```

---

## EKS Cluster

The EKS cluster is provisioned using the Terraform AWS EKS module:

```hcl
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.1.3"
}
```

The cluster configuration includes:

```text
Cluster name:       myapp-eks-cluster
Kubernetes version: 1.33
Node group:         dev
Desired nodes:      3
Minimum nodes:      1
Maximum nodes:      3
AMI type:           AL2023_x86_64_STANDARD
Instance type:      t2.small
```

The EKS cluster also enables:

- CoreDNS
- kube-proxy
- Amazon VPC CNI
- EKS Pod Identity Agent

---

## EKS Node Security Group

During testing, the NGINX pods were running successfully, but communication between pods located on different worker nodes was timing out on TCP port 80.

Direct communication with an NGINX pod on the same worker node succeeded, while communication to an NGINX pod on another worker node timed out.

The issue was traced to the EKS worker-node security group.

A self-referencing TCP port 80 ingress rule was first tested manually to confirm the root cause. After confirming that the rule restored cross-node HTTP communication, the permanent fix was added to Terraform:

```hcl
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
```

Terraform then created the security-group rule as a managed infrastructure resource.

This ensured that the networking fix became part of the Infrastructure as Code configuration rather than remaining a manual AWS configuration.

---

## Provision the Infrastructure

Navigate to the EKS Terraform directory:

```bash
cd eks
```

Initialize Terraform:

```bash
terraform init
```

Review the execution plan:

```bash
terraform plan
```

Provision the infrastructure:

```bash
terraform apply
```

Because the infrastructure is defined in Terraform, the same EKS environment can be recreated without manually rebuilding the individual AWS resources.

---

## Part 2 - Configure Access to the EKS Cluster

After Terraform successfully provisioned the EKS cluster, the next step was to configure local access to the Kubernetes API.

Terraform creates the EKS infrastructure, but tools such as `kubectl` and Ansible still require Kubernetes connection information and AWS authentication details to communicate with the cluster. This is provided through a kubeconfig file.

## Generate the EKS Kubeconfig in the Current Working Directory

From inside the `eks/` directory, I generated a dedicated kubeconfig for the newly provisioned cluster:

```bash
aws eks update-kubeconfig \
  --region us-east-2 \
  --name myapp-eks-cluster \
  --kubeconfig ./kubeconfig_myapp-eks-cluster
```

Because the command was executed from inside the `eks/` directory, using:

```text
./kubeconfig_myapp-eks-cluster
```

created the kubeconfig in the current working directory instead of requiring the complete absolute filesystem path in the AWS CLI command.

The resulting local project location is:

```text
eks/kubeconfig_myapp-eks-cluster
```

The kubeconfig is a local cluster-access file and is intentionally excluded from Git.

---

## Export the Kubeconfig for kubectl

After creating the file, I exported it using the standard `KUBECONFIG` environment variable:

```bash
export KUBECONFIG=./kubeconfig_myapp-eks-cluster
```

This allowed `kubectl` to automatically use the dedicated EKS kubeconfig.

Cluster connectivity was verified with:

```bash
kubectl get nodes
```

The command successfully returned three worker nodes in `Ready` status, confirming that the EKS cluster was running and the local Kubernetes client could communicate with it.

The workflow at this stage was:

```text
Terraform
    |
    v
Provision EKS
    |
    v
aws eks update-kubeconfig
    |
    v
./kubeconfig_myapp-eks-cluster
    |
    v
export KUBECONFIG=...
    |
    v
kubectl get nodes
    |
    v
3 Ready EKS Worker Nodes
```

---

## Export the Kubeconfig for Ansible

The Ansible playbook was executed from WSL.

Because the project is stored on the Windows filesystem, WSL accesses the same kubeconfig through the mounted `/mnt/c/` filesystem.

For the Ansible Kubernetes collection, I exported the kubeconfig using `K8S_AUTH_KUBECONFIG`:

```bash
export K8S_AUTH_KUBECONFIG=/mnt/c/Users/josep/OneDrive/Desktop/Tech-world-terraform-module/eks/kubeconfig_myapp-eks-cluster
```

This allows `kubernetes.core.k8s` to locate the kubeconfig without repeating a `kubeconfig:` parameter inside every Ansible task.

Therefore, the same generated kubeconfig supports both tools:

```text
               kubeconfig_myapp-eks-cluster
                         |
              +----------+----------+
              |                     |
              v                     v
       KUBECONFIG            K8S_AUTH_KUBECONFIG
              |                     |
              v                     v
          kubectl                 Ansible
              |                     |
              +----------+----------+
                         |
                         v
                   EKS API Server
```

This demonstrates the separation between infrastructure provisioning and cluster administration: Terraform creates the cluster, while kubeconfig provides authenticated access for Kubernetes management tools.

---

## Part 3 - Deploy to EKS with Ansible

## Preparing the Ansible Environment

Before running the playbook, I prepared the Ansible control environment with the Python dependencies required by the Ansible Kubernetes modules.

The Python modules used included:

- `yaml`, provided by PyYAML
- `kubernetes`, the Python Kubernetes client
- `jsonpatch`

I verified these dependencies directly in the same environment used to run Ansible:

```bash
python3 -c "import yaml"
python3 -c "import kubernetes"
python3 -c "import jsonpatch"
```

During the setup, an initial check using:

```bash
python3 -c "import YAML"
```

returned:

```text
ModuleNotFoundError: No module named 'YAML'
```

The correct Python import is lowercase:

```bash
python3 -c "import yaml"
```

This also demonstrated that Python module imports are case-sensitive.

The Ansible Kubernetes collection used by the playbook is:

```text
kubernetes.core
```

It can be installed with:

```bash
ansible-galaxy collection install kubernetes.core
```

The supporting Python packages can be installed when required with:

```bash
python3 -m pip install kubernetes PyYAML jsonpatch
```

These dependencies are important because Ansible is not SSHing into the EKS worker nodes to deploy the Kubernetes workload. The `kubernetes.core.k8s` module uses the Python Kubernetes client and kubeconfig to communicate with the Kubernetes API.

---

## Ansible Deployment

The Ansible deployment files are grouped under:

```text
deploy-to-eks-cluster/
```

The playbook performs two main operations:

1. Creates the `my-app` Kubernetes namespace.
2. Deploys the NGINX Kubernetes manifest into the namespace.

The playbook runs against localhost:

```yaml
hosts: localhost
connection: local
```

Ansible therefore executes on the control machine and communicates with the EKS Kubernetes API rather than SSHing into the Kubernetes worker nodes.

---

## Evolution of Kubeconfig Handling in the Playbook

The initial implementation declared the kubeconfig path directly in each Kubernetes task:

```yaml
kubeconfig: /path/to/kubeconfig_myapp-eks-cluster
```

For example:

```yaml
- name: Create a k8s namespace
  kubernetes.core.k8s:
    name: my-app
    api_version: v1
    kind: Namespace
    state: present
    kubeconfig: /path/to/kubeconfig_myapp-eks-cluster
```

This worked, but required repeating a machine-specific kubeconfig path.

The playbook was subsequently refactored to use:

```bash
export K8S_AUTH_KUBECONFIG=/path/to/kubeconfig_myapp-eks-cluster
```

The active Kubernetes tasks no longer need to contain the kubeconfig path:

```yaml
- name: Create Kubernetes namespace
  kubernetes.core.k8s:
    name: my-app
    api_version: v1
    kind: Namespace
    state: present
```

The original approach is retained as comments in the playbook to show the progression of the implementation.

---

## Portable Kubernetes Manifest Path

The NGINX manifest is now stored with the Ansible deployment:

```text
deploy-to-eks-cluster/nginx-deployment.yaml
```

Instead of using an absolute machine-specific path, the playbook references the manifest relative to its own location:

```yaml
src: "{{ playbook_dir }}/nginx-deployment.yaml"
```

This makes the repository easier to clone and execute from another environment.

---

## Run the Ansible Playbook

From WSL, navigate to the Ansible deployment directory:

```bash
cd /mnt/c/Users/josep/OneDrive/Desktop/Tech-world-terraform-module/deploy-to-eks-cluster
```

Export the EKS kubeconfig:

```bash
export K8S_AUTH_KUBECONFIG=/mnt/c/Users/josep/OneDrive/Desktop/Tech-world-terraform-module/eks/kubeconfig_myapp-eks-cluster
```

Run the playbook:

```bash
ansible-playbook deploy-to-k8s.yaml
```

A successful idempotent rerun produced:

```text
PLAY RECAP
localhost : ok=3 changed=0 unreachable=0 failed=0 skipped=0 rescued=0 ignored=0
```

The `changed=0` result shows that the namespace and Kubernetes resources were already in the desired state and Ansible did not unnecessarily recreate them.

---

## Part 4 - Kubernetes Application

## NGINX Deployment

The Kubernetes manifest creates an NGINX Deployment with three replicas:

```yaml
spec:
  replicas: 3
```

The application uses:

```text
nginx:1.14.2
```

and exposes container port 80.

The Deployment uses:

```yaml
app: nginx
```

as its application label.

---

## LoadBalancer Service

The same Kubernetes manifest creates a Service of type:

```yaml
type: LoadBalancer
```

The Service exposes:

```text
Service port: 80
Target port:  80
Protocol:     TCP
```

Its selector:

```yaml
app: nginx
```

routes traffic to the NGINX pods.

AWS provisions an external load balancer for the Kubernetes Service.

---

## Part 5 - Verification

## Verify Kubernetes Resources

Verify the namespace:

```bash
kubectl get namespace my-app
```

Verify the pods and their worker-node placement:

```bash
kubectl get pods -n my-app -o wide
```

Verify the Service:

```bash
kubectl get svc nginx-service -n my-app
```

The deployment was verified with three NGINX pods distributed across the three EKS worker nodes.

---

## Verify Internal Service Communication

A temporary curl pod was used to test the Kubernetes Service from inside the cluster:

```bash
kubectl run curl-service \
  --image=curlimages/curl \
  -n my-app \
  --restart=Never \
  --command -- \
  curl -v --max-time 10 http://nginx-service
```

The test successfully resolved the Service ClusterIP, connected to port 80, and returned:

```text
HTTP/1.1 200 OK
Server: nginx/1.14.2
```

This confirmed that internal Kubernetes Service routing was functioning correctly.

---

## Verify External Application Access

The externally accessible AWS load balancer hostname can be retrieved with:

```bash
kubectl get svc nginx-service -n my-app
```

The endpoint can then be tested with:

```bash
curl -v --max-time 10 http://<LOAD-BALANCER-DNS-NAME>
```

The external test successfully returned:

```text
HTTP/1.1 200 OK
Server: nginx/1.14.2
```

and the default:

```text
Welcome to nginx!
```

page.

This verified the complete request path:

```text
External Client
      |
      v
AWS Load Balancer
      |
      v
EKS Worker Nodes
      |
      v
Kubernetes Service
      |
      v
NGINX Pods
      |
      v
HTTP 200 OK
```

---

## Troubleshooting and Root Cause Analysis

One of the most valuable parts of the project was troubleshooting the networking path rather than assuming that healthy pods meant the complete application path was healthy.

The NGINX pods initially showed:

```text
Running
Ready: True
```

and the Kubernetes Service contained valid pod endpoints.

However, requests through the Service and external load balancer timed out.

A temporary curl pod was then used to test the NGINX pod IPs directly.

Communication to an NGINX pod located on the same worker node succeeded and returned HTTP `200 OK`, while communication to an NGINX pod on another worker node timed out.

This isolated the problem to cross-node communication rather than:

- the NGINX container,
- the Kubernetes Deployment,
- the Service selector,
- or the application itself.

The EKS worker-node security group was inspected and a self-referencing TCP port 80 ingress rule was tested.

After the rule was added, direct cross-node pod communication succeeded.

The Kubernetes Service was tested again and returned:

```text
HTTP/1.1 200 OK
```

The external AWS load balancer was also tested and returned:

```text
HTTP/1.1 200 OK
```

After confirming the root cause manually, the security-group rule was incorporated into Terraform so that the fix became reproducible Infrastructure as Code.

This troubleshooting process reinforced the value of testing the networking path layer by layer:

```text
Container
    |
    v
Pod
    |
    v
Pod-to-Pod Networking
    |
    v
Kubernetes Service
    |
    v
Worker Node Networking
    |
    v
AWS Load Balancer
    |
    v
External Client
```

---

## Security and Repository Practices

Local, generated, state, and cluster-access files are excluded from the repository through `.gitignore`.

Examples include:

```text
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
*.tfvars.json
.terraform.lock.hcl
eks/kubeconfig_myapp-eks-cluster
```

The kubeconfig is not committed because it is a local cluster-access configuration file.

Terraform state and local variable files are also excluded from the repository.

Machine-specific paths were removed from the active Ansible Kubernetes tasks. Kubeconfig is supplied at runtime, while the Kubernetes manifest is referenced using `playbook_dir`.

---

## What I Learned

This project demonstrated the practical value of reusable Infrastructure as Code.

Because the EKS infrastructure had already been defined with Terraform, I was able to reuse the existing code and recreate the environment for this deployment rather than manually provisioning another Kubernetes cluster.

It also demonstrated how Terraform and Ansible solve different parts of the automation lifecycle.

Terraform manages the infrastructure lifecycle by provisioning the AWS networking resources, EKS cluster, managed node group, cluster add-ons, and required security-group configuration.

AWS CLI and kubeconfig bridge the infrastructure and Kubernetes administration layers by providing authenticated cluster access.

Ansible then operates at the deployment layer by communicating with the Kubernetes API, creating the application namespace, and applying the Kubernetes application manifest.

I gained practical experience with:

- Reusing Infrastructure as Code
- Terraform AWS modules
- Amazon EKS
- Managed EKS node groups
- AWS VPC networking
- Public and private subnet design
- Kubernetes subnet tagging
- NAT Gateway configuration
- EKS cluster add-ons
- AWS CLI EKS kubeconfig generation
- `KUBECONFIG`
- `K8S_AUTH_KUBECONFIG`
- Ansible `kubernetes.core.k8s`
- Python Kubernetes client dependencies
- PyYAML
- `jsonpatch`
- Kubernetes namespaces
- Kubernetes Deployments
- Kubernetes Services
- AWS LoadBalancer integration
- Kubernetes service discovery
- Pod-to-pod networking
- EKS worker-node security groups
- Terraform-managed security-group rules
- Troubleshooting cross-node connectivity
- Ansible idempotency
- WSL-based Ansible execution

Most importantly, the project demonstrated a complete automation workflow in which existing Infrastructure as Code can recreate the target platform, Kubernetes access can be configured programmatically, and Ansible can then deploy workloads to that platform.

---

## End-to-End Workflow

```text
Existing Terraform EKS Code
            |
            v
   terraform init / plan
            |
            v
      terraform apply
            |
            v
       AWS VPC + EKS
            |
            v
    3 Managed Worker Nodes
            |
            v
 aws eks update-kubeconfig
            |
            v
kubeconfig_myapp-eks-cluster
            |
      +-----+-----+
      |           |
      v           v
 KUBECONFIG   K8S_AUTH_KUBECONFIG
      |           |
      v           v
   kubectl      Ansible
      |           |
      +-----+-----+
            |
            v
       EKS API Server
            |
            v
    Create my-app Namespace
            |
            v
     Deploy NGINX Manifest
            |
            v
       3 NGINX Pods
            |
            v
    LoadBalancer Service
            |
            v
      AWS Load Balancer
            |
            v
        HTTP 200 OK
```
