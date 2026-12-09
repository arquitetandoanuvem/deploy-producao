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

  validation {
    condition     = can(regex("^[a-z0-9]{2,5}$", var.regiao_abreviada))
    error_message = "Use de 2 a 5 letras minúsculas ou números na abreviação da região."
  }
}

variable "regioes_permitidas" {
  description = "Regiões aceitas pelo guarda-corpo de regiões."
  type        = list(string)
  default     = ["sa-east-1"]

  validation {
    condition     = length(var.regioes_permitidas) > 0
    error_message = "Informe pelo menos uma região permitida."
  }
}

variable "zona" {
  description = "Zona de disponibilidade das sub-redes, dentro da região."
  type        = string
  default     = "sa-east-1a"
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
  description = "Tags exigidas pelo guarda-corpo na criação de recursos."
  type        = list(string)
  default     = ["LandingZone", "CentroCusto", "Ambiente"]

  validation {
    condition     = length(var.tags_obrigatorias) > 0
    error_message = "Informe pelo menos uma tag obrigatória."
  }
}

variable "faixa_hub" {
  description = "Faixa de endereços da VPC do hub."
  type        = string
  default     = "10.10.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_hub, 0)) && endswith(var.faixa_hub, "/16")
    error_message = "A faixa do hub precisa ser um bloco /16 válido, como 10.10.0.0/16."
  }
}

variable "faixa_spoke" {
  description = "Faixa de endereços da VPC spoke."
  type        = string
  default     = "10.11.0.0/16"

  validation {
    condition     = can(cidrhost(var.faixa_spoke, 0)) && endswith(var.faixa_spoke, "/16")
    error_message = "A faixa do spoke precisa ser um bloco /16 válido, como 10.11.0.0/16."
  }
}
