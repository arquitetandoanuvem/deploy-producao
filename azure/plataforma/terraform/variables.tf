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
  description = "Região onde os resource groups são criados."
  type        = string
  default     = "brazilsouth"
}

variable "regiao_abreviada" {
  description = "Abreviação da região usada no fim dos nomes."
  type        = string
  default     = "brs"

  validation {
    condition     = can(regex("^[a-z]{2,5}$", var.regiao_abreviada))
    error_message = "Use de 2 a 5 letras minúsculas na abreviação da região."
  }
}

variable "regioes_permitidas" {
  description = "Regiões aceitas pela policy de regiões permitidas."
  type        = list(string)
  default     = ["brazilsouth"]

  validation {
    condition     = length(var.regioes_permitidas) > 0
    error_message = "Informe pelo menos uma região permitida."
  }
}

variable "centro_custo" {
  description = "Valor da tag CentroCusto."
  type        = string
  default     = "ti-plataforma"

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

variable "tags_obrigatorias" {
  description = "Tags que todo resource group da assinatura precisa ter."
  type        = list(string)
  default     = ["LandingZone", "CentroCusto", "Ambiente"]

  validation {
    condition     = length(var.tags_obrigatorias) > 0
    error_message = "Informe pelo menos uma tag obrigatória."
  }
}

variable "faixa_hub" {
  description = "Faixa de endereços da VNet do hub."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_hub, 0)) && endswith(var.faixa_hub, "/16")
    error_message = "A faixa do hub precisa ser um bloco /16 válido, como 10.0.0.0/16."
  }
}

variable "faixa_spoke" {
  description = "Faixa de endereços da VNet spoke."
  type        = string
  default     = "10.1.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_spoke, 0)) && endswith(var.faixa_spoke, "/16")
    error_message = "A faixa do spoke precisa ser um bloco /16 válido, como 10.1.0.0/16."
  }
}

variable "cota_diaria_logs_gb" {
  description = "Limite diário de ingestão do workspace de logs, em GB."
  type        = number
  default     = 1

  validation {
    condition     = var.cota_diaria_logs_gb >= 1
    error_message = "O limite diário de logs precisa ser de pelo menos 1 GB."
  }
}
