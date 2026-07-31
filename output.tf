output "vpc_id" {
  value = aws_vpc.myapp-vpc.id
}
output "aws_ami_id" {
  value = data.aws_ami.latest-amazon-linux-image.id
}
output "instance_type" {
  value = var.instance_type
}
output "ec2_public_ip" {
  value = aws_instance.myapp-server.public_ip
}