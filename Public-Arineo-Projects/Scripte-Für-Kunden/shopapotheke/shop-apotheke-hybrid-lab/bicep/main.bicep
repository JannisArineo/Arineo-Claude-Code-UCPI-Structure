targetScope = 'subscription'

param customerName string
param domainName string
param domainNetbios string
param location string = 'westeurope'
param vmSizeDc string = 'Standard_D2s_v3'
param vmSizeClient string = 'Standard_D2s_v3'
param adminUsername string = 'labadmin'
@secure()
param adminPassword string
param testUserCount int = 10
param mfaForAll bool = true
param adminSessionHours int = 4
param userSessionHours int = 8

var resourceGroupName = 'rg-hybrid-lab-${customerName}'

resource rg 'Microsoft.Resources/resourceGroups@2023-07-01' = {
  name: resourceGroupName
  location: location
}

module vnet 'modules/vnet.bicep' = {
  name: 'vnet-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
  }
}

module nsg 'modules/nsg.bicep' = {
  name: 'nsg-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
  }
}

module keyVault 'modules/keyvault.bicep' = {
  name: 'keyvault-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
  }
}

module vmDc 'modules/vm-dc.bicep' = {
  name: 'vm-dc-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
    vmSize: vmSizeDc
    adminUsername: adminUsername
    adminPassword: adminPassword
    subnetId: vnet.outputs.subnetId
    nsgId: nsg.outputs.nsgId
  }
}

module vmClient 'modules/vm-client.bicep' = {
  name: 'vm-client-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
    vmSize: vmSizeClient
    adminUsername: adminUsername
    adminPassword: adminPassword
    subnetId: vnet.outputs.subnetId
    nsgId: nsg.outputs.nsgId
  }
}

output resourceGroupName string = resourceGroupName
output dcVmName string = vmDc.outputs.vmName
output clientVmName string = vmClient.outputs.vmName
output dcPrivateIp string = vmDc.outputs.privateIp
output clientPrivateIp string = vmClient.outputs.privateIp
output keyVaultName string = keyVault.outputs.keyVaultName
output domainName string = domainName
output domainNetbios string = domainNetbios
output testUserCount int = testUserCount
output mfaForAll bool = mfaForAll
output adminSessionHours int = adminSessionHours
output userSessionHours int = userSessionHours
