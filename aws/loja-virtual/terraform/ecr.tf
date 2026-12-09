resource "aws_ecr_repository" "loja" {
  name                 = "${var.prefixo}-loja"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.loja.arn
  }

  tags = local.tags
}

resource "aws_ecr_lifecycle_policy" "loja" {
  repository = aws_ecr_repository.loja.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Mantem so as 5 ultimas imagens"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}
