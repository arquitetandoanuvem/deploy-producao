variable "prefixo" {
  description = "Prefixo dos nomes dos recursos, o mesmo da plataforma."
  type        = string
  default     = "arquitetandoanuvem"

  validation {
    condition     = can(regex("^[a-z0-9]{2,20}$", var.prefixo))
    error_message = "Use de 2 a 20 caracteres, só letras minúsculas e números."
  }
}

variable "regiao" {
  description = "Região da loja, uma das permitidas pela plataforma."
  type        = string
  default     = "brazilsouth"
}

variable "regiao_abreviada" {
  description = "Abreviação da região usada no fim dos nomes."
  type        = string
  default     = "brs"
}

variable "centro_custo" {
  description = "Valor da tag CentroCusto."
  type        = string
  default     = "loja-virtual"

  validation {
    condition     = length(trimspace(var.centro_custo)) > 0
    error_message = "A tag CentroCusto não pode ficar vazia."
  }
}

variable "ambiente" {
  description = "Valor da tag Ambiente."
  type        = string
  default     = "demo"

  validation {
    condition     = length(trimspace(var.ambiente)) > 0
    error_message = "A tag Ambiente não pode ficar vazia."
  }
}

variable "ip_cloud_shell" {
  description = "IP público do Cloud Shell, descoberto pelo implantar.sh com curl -4 -s ifconfig.me."
  type        = string

  validation {
    condition     = can(regex("^(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])(\\.(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])){3}$", var.ip_cloud_shell)) && var.ip_cloud_shell != "0.0.0.0"
    error_message = "Informe o IPv4 público do Cloud Shell, como 203.0.113.10."
  }
}

variable "ip_liberado" {
  description = "IP extra liberado para a loja, a API do cluster, o banco e o Key Vault. Vazio libera só o Cloud Shell."
  type        = string
  default     = ""

  validation {
    condition     = var.ip_liberado == "" || (can(regex("^(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])(\\.(25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])){3}$", var.ip_liberado)) && var.ip_liberado != "0.0.0.0")
    error_message = "Informe um IPv4 único, como 198.51.100.20, ou deixe vazio. Faixas e 0.0.0.0 não são aceitos."
  }
}

variable "faixa_spoke" {
  description = "Faixa de endereços do spoke loja-virtual."
  type        = string
  default     = "10.2.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_spoke, 0)) && endswith(var.faixa_spoke, "/16")
    error_message = "A faixa do spoke precisa ser um bloco /16 válido, como 10.2.0.0/16."
  }
}

variable "faixas_ocupadas" {
  description = "Faixas da plataforma (hub e spoke) que o spoke da loja não pode repetir."
  type        = list(string)
  default     = ["10.0.0.0/16", "10.1.0.0/16"]
}

variable "tamanho_no" {
  description = "Tamanho das VMs dos nós do AKS."
  type        = string
  default     = "Standard_B2ms"
}

variable "quantidade_nos" {
  description = "Quantidade de nós do AKS."
  type        = number
  default     = 2

  validation {
    condition     = var.quantidade_nos >= 1 && var.quantidade_nos <= 5
    error_message = "Use de 1 a 5 nós."
  }
}

variable "grupos_admin_cluster" {
  description = "Object IDs de grupos do Entra ID com acesso de administrador ao cluster, como o grp-arquitetandoanuvem-plataforma."
  type        = list(string)
  default     = []
}
