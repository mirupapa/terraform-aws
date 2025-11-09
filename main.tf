# terraform versionと aws gcp などのプロバイダーとバージョンを指定する
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

# aws プロバイダの設定
provider "aws" {
  region = var.aws_region
}

# vpc リソースの作成　vpcはvirtual private cloudの略　ネットワークのこと
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16" # vpcのcidrブロックを指定する
  enable_dns_hostnames = true # ホスト名のDNSサポートを有効にする
  enable_dns_support = true # DNSサーバーのサポートを有効にする
  tags = {
    Name = "terraform-vpc"
  }
}

# subnet リソースの作成
# public subnetはインターネットに接続できるサブネット ネットからアクセス可能なネットワークのこと
resource "aws_subnet" "public" {
  vpc_id = aws_vpc.main.id # vpcのidを指定する
  cidr_block = "10.0.1.0/24" # サブネットのcidrブロックを指定する 最後の.0 0~255個
  map_public_ip_on_launch = true # インターネットに接続できるサブネットの場合はtrueにする
  availability_zone = "${var.aws_region}a" # サブネットの可用性ゾーンを指定する
  tags = {
    Name = "terraform-public-subnet"
  }
}

# internet gateway リソースの作成　ｖｐｃとインターネットを接続するためのゲートウェイ
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id # vpcのidを指定する
  tags = {
    Name = "terraform-igw"
  }
}

# ルートテーブル
# ネットワークトラフィックの経路を定義
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  
  route {
    cidr_block = "0.0.0.0/0"  # すべての宛先（インターネット全体）
    gateway_id = aws_internet_gateway.main.id  # インターネットゲートウェイ経由で通信
  }
  
  tags = { Name = "terraform-public-rt" }
}

# ルートテーブルとサブネットの関連付け
# サブネットにルートテーブルを適用
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# セキュリティグループ
# ファイアウォールのルール定義（どのポートからの通信を許可するか）
resource "aws_security_group" "web" {
  name        = "terraform-web-sg"
  description = "Security group for web server"
  vpc_id      = aws_vpc.main.id

  # インバウンドルール（外部からの通信）：HTTP
  ingress {
    from_port   = 80           # 開始ポート
    to_port     = 80           # 終了ポート
    protocol    = "tcp"        # プロトコル
    cidr_blocks = ["0.0.0.0/0"]  # すべてのIPアドレスから許可
    description = "Allow HTTP"
  }

  # インバウンドルール：HTTPs（HTTPS）
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow HTTPS"
  }

  # インバウンドルール：SSH（サーバーにリモート接続するため）
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]  # 本番環境では自社IPのみに制限推奨
    description = "Allow SSH"
  }

  # アウトバウンドルール（サーバーから外部への通信）
  egress {
    from_port   = 0              # すべてのポート
    to_port     = 0
    protocol    = "-1"           # すべてのプロトコル
    cidr_blocks = ["0.0.0.0/0"]  # すべての宛先へ許可
  }

  tags = { Name = "terraform-web-sg" }
}

# SSHキーペアの生成
resource "tls_private_key" "web_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# AWSキーペアの作成
resource "aws_key_pair" "web_key" {
  key_name   = "terraform-web-key"
  public_key = tls_private_key.web_key.public_key_openssh
  
  tags = {
    Name = "terraform-web-key"
  }
}

# 秘密鍵をローカルファイルに保存
resource "local_file" "private_key" {
  content         = tls_private_key.web_key.private_key_pem
  filename        = "${path.module}/terraform-web-key.pem"
  file_permission = "0400"  # 読み取り専用
}

# EC2インスタンス（仮想サーバー）
resource "aws_instance" "web" {
  ami                    = var.ami_id  # Amazon Machine Image（OSのテンプレート）
  instance_type          = "t2.micro"  # インスタンスタイプ（CPU・メモリのスペック）
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  key_name               = aws_key_pair.web_key.key_name  # キーペアを指定　
  
  user_data = <<-EOF
              #!/bin/bash
              sudo apt update -y
              sudo apt install -y apache2
              systemctl start apache2
              systemctl enable apache2
              echo "<h1>Hello from Terraform</h1>" | sudo tee /var/www/html/index.html
              EOF
  
  tags = { Name = "terraform-web-server" }
}