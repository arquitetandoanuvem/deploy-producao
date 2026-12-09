variable "prefixo" {
  description = "Prefixo dos nomes dos recursos."
  type        = string
  default     = "arquitetandoanuvem"

  validation {
    condition     = can(regex("^[a-z0-9]{2,20}$", var.prefixo))
    error_message = "Use de 2 a 20 caracteres, só letras minúsculas e números."
  }
}

variable "regiao" {
  description = "Região onde os recursos são criados."
  type        = string
  default     = "sa-east-1"
}

variable "regiao_abreviada" {
  description = "Abreviação da região usada no fim dos nomes."
  type        = string
  default     = "sae1"
}

variable "zonas" {
  description = "As duas zonas de disponibilidade usadas pela VPC da loja."
  type        = list(string)
  default     = ["sa-east-1a", "sa-east-1b"]

  validation {
    condition     = length(var.zonas) == 2 && length(distinct(var.zonas)) == 2
    error_message = "Informe exatamente duas zonas diferentes."
  }
}

variable "centro_custo" {
  description = "Valor da tag CentroCusto."
  type        = string
  default     = "loja-virtual"
}

variable "ambiente" {
  description = "Valor da tag Ambiente."
  type        = string
  default     = "demo"
}

variable "ip_cloud_shell" {
  description = "IP público do CloudShell que roda a implantação."
  type        = string

  validation {
    condition     = can(regex("^(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])(\\.(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])){3}$", var.ip_cloud_shell)) && var.ip_cloud_shell != "0.0.0.0"
    error_message = "Informe o IPv4 público do CloudShell, como 203.0.113.10."
  }
}

variable "ip_liberado" {
  description = "IP adicional liberado para a loja, a API do cluster e o banco. Vazio para nenhum."
  type        = string
  default     = ""

  validation {
    condition     = var.ip_liberado == "" || (can(regex("^(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])(\\.(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])){3}$", var.ip_liberado)) && var.ip_liberado != "0.0.0.0")
    error_message = "Informe um IPv4 válido, diferente de 0.0.0.0, ou deixe vazio."
  }
}

variable "faixa_spoke" {
  description = "Faixa de endereços da VPC da loja."
  type        = string
  default     = "10.12.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_spoke, 0)) && endswith(var.faixa_spoke, "/16")
    error_message = "A faixa da loja precisa ser um bloco /16 válido, como 10.12.0.0/16."
  }
}

variable "faixas_ocupadas" {
  description = "Faixas já usadas pela plataforma, que a VPC da loja não pode repetir."
  type        = list(string)
  default     = ["10.10.0.0/16", "10.11.0.0/16"]
}

variable "tipo_no" {
  description = "Tipo de instância dos nós do EKS."
  type        = string
  default     = "t3.medium"
}

variable "quantidade_nos" {
  description = "Quantidade de nós do node group."
  type        = number
  default     = 2

  validation {
    condition     = var.quantidade_nos >= 1 && var.quantidade_nos <= 5
    error_message = "Use de 1 a 5 nós."
  }
}

variable "versao_kubernetes" {
  description = "Versão do Kubernetes. Vazio usa a versão padrão do EKS."
  type        = string
  default     = null
}

variable "versao_aurora" {
  description = "Versão principal do Aurora PostgreSQL."
  type        = string
  default     = "16"
}

variable "administradores_cluster" {
  description = "ARNs de roles ou usuários IAM extras com acesso de admin ao cluster."
  type        = list(string)
  default     = []
}
