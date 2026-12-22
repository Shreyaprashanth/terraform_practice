# ------------------------------------------------------------
# Task: VPC, Internet Gateway, public and private subnets,
# NAT Gateway, 2 route tables, 2 instances (public + private)
# Region and zone are variables below, so they change in one place
# ------------------------------------------------------------

provider "aws" {
  region = var.region
}

# Change these values before running terraform apply
variable "region" {
  description = "AWS region"
  default     = "ap-south-1" # Mumbai
}

variable "az" {
  description = "Availability Zone inside the region"
  default     = "ap-south-1a"
}

variable "key_name" {
  description = "Key pair (.ppk) for the public instance, used in PuTTY"
  default     = "shreya-public-key"
}

variable "private_key_name" {
  description = "Key pair (.pem) for the private instance"
  default     = "shreya-private-key"
}

variable "my_ip" {
  description = "Your public IP with /32, allowed to SSH into the public instance"
  default     = "0.0.0.0/0" # replace with your IP, for example 49.36.10.20/32
}

# 1. VPC
resource "aws_vpc" "lab_example" {
  cidr_block           = "10.0.0.0/16"
  instance_tenancy     = "default"
  enable_dns_hostnames = true

  tags = {
    Name = "lab_vpc"
  }
}

# 2. Internet Gateway, attached to the VPC
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.lab_example.id

  tags = {
    Name = "lab_igw"
  }
}

# 3. Public subnet (instances here get a public IP)
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.lab_example.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = var.az
  map_public_ip_on_launch = true

  tags = {
    Name = "lab_public_subnet"
  }
}

# 4. Private subnet (no public IP)
resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.lab_example.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = var.az

  tags = {
    Name = "lab_private_subnet"
  }
}

# 5. Elastic IP for the NAT Gateway
resource "aws_eip" "nat_eip" {
  domain = "vpc"

  tags = {
    Name = "lab_nat_eip"
  }
}

# 6. NAT Gateway (zonal), placed in the PUBLIC subnet
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat_eip.id
  subnet_id     = aws_subnet.public.id

  tags = {
    Name = "lab_nat_gw"
  }

  depends_on = [aws_internet_gateway.igw]
}

# 7. Public route table: internet traffic goes to the Internet Gateway
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.lab_example.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "lab_public_rt"
  }
}

# 8. Private route table: internet traffic goes to the NAT Gateway
resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.lab_example.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }

  tags = {
    Name = "lab_private_rt"
  }
}

# 9. Attach each route table to its subnet
resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table_association" "private_assoc" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private_rt.id
}

# 10. Security groups
# Public instance: SSH from your IP
resource "aws_security_group" "public_sg" {
  name   = "lab_public_sg"
  vpc_id = aws_vpc.lab_example.id

  ingress {
    description = "SSH from my IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "lab_public_sg"
  }
}

# Private instance: SSH only from the public instance (bastion)
resource "aws_security_group" "private_sg" {
  name   = "lab_private_sg"
  vpc_id = aws_vpc.lab_example.id

  ingress {
    description     = "SSH from the public instance only"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.public_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "lab_private_sg"
  }
}

# Latest Ubuntu 24.04 image
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# 11. Public instance (also works as the bastion host)
resource "aws_instance" "public_instance" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.public_sg.id]
  key_name               = var.key_name

  tags = {
    Name = "lab_public_instance"
  }
}

# 12. Private instance (no public IP)
resource "aws_instance" "private_instance" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.private_sg.id]
  key_name               = var.private_key_name

  tags = {
    Name = "lab_private_instance"
  }
}

# Printed after terraform apply
output "public_instance_ip" {
  value = aws_instance.public_instance.public_ip
}

output "private_instance_ip" {
  value = aws_instance.private_instance.private_ip
}

