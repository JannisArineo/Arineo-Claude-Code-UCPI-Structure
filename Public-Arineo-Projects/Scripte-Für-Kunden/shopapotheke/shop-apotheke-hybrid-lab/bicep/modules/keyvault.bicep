param location string
param customerName string
param tenantId string = subscription().tenantId

// Name max 24 Zeichen, muss global eindeutig sein.
// Hash-Suffix verhindert Kollisionen zwischen customerNames mit gleichem Praefix
// (z.B. "shopapotheke-test" und "shopapotheke-testvm" wuerden sonst denselben Namen ergeben).
var kvName = 'kv-${take(customerName, 10)}-${take(uniqueString(customerName), 6)}'

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: kvName
  location: location
  properties: {
    sku: {
      family: 'A'
      name: 'standard'
    }
    tenantId: tenantId
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enabledForDeployment: true
    enabledForTemplateDeployment: true
    accessPolicies: []
  }
}

output keyVaultId string = keyVault.id
output keyVaultName string = keyVault.name
output keyVaultUri string = keyVault.properties.vaultUri
