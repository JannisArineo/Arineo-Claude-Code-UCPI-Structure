targetScope = 'subscription'

param customerName string
param domainName string
param domainNetbios string
// Wird von main.bicep nicht fuer Azure-Ressourcen verwendet - nur hier deklariert, damit die
// Parameterdatei diesen Wert enthalten darf (ARM validiert sonst unbekannte Parameter als Fehler).
// Tatsaechlich genutzt in deploy.ps1 / scripts/06-ensure-local-ad-testusers.ps1 fuer den
// UPN-Suffix der Testuser (z.B. echte, verifizierte Cloud-Domain statt der lokalen .local-Domain).
param upnSuffix string = ''
// Ebenfalls nicht fuer Azure-Ressourcen verwendet - nur deklariert, damit die Parameterdatei
// diese Werte enthalten darf. Tatsaechlich genutzt in deploy.ps1 fuer den Tenant-Switch vor
// [6/6] (entraTenantId) bzw. den Resize-Schritt [5b/6] nach dem Setup (vmSize*Final).
param entraTenantId string = ''
param vmSizeDcFinal string = ''
param vmSizeClientFinal string = ''
param location string = 'westeurope'
param vmSizeDc string = 'Standard_B2ms'
param vmSizeClient string = 'Standard_B2ms'
param adminUsername string = 'labadmin'
@secure()
param adminPassword string
param testUserCount int = 10
param mfaForAll bool = true
param adminSessionHours int = 4
param userSessionHours int = 8

// ── Landing-Zone-Modus: vorhandenes VNet/Subnets statt eigenem, isoliertem Netz ──
param useExistingNetwork bool = false
param existingSubnetIdServer string = ''
param existingSubnetIdClient string = ''

// ── Name-Overrides fuer Umgebungen mit eigener Namenskonvention (z.B. sae-weu-) ──
param resourceGroupNameOverride string = ''
param dcVmNameOverride string = ''
param clientVmNameOverride string = ''
param dcNicNameOverride string = ''
param clientNicNameOverride string = ''
param dcDiskNameOverride string = ''
param clientDiskNameOverride string = ''
param vnetNameOverride string = ''
param nsgNameOverride string = ''

var resourceGroupName = empty(resourceGroupNameOverride) ? 'rg-hybrid-lab-${customerName}' : resourceGroupNameOverride

resource rg 'Microsoft.Resources/resourceGroups@2023-07-01' = {
  name: resourceGroupName
  location: location
}

module vnet 'modules/vnet.bicep' = if (!useExistingNetwork) {
  name: 'vnet-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
    vnetNameOverride: vnetNameOverride
  }
}

module nsg 'modules/nsg.bicep' = if (!useExistingNetwork) {
  name: 'nsg-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
    nsgNameOverride: nsgNameOverride
  }
}

var subnetIdServer = useExistingNetwork ? existingSubnetIdServer : vnet.outputs.subnetId
var subnetIdClient = useExistingNetwork ? existingSubnetIdClient : vnet.outputs.subnetId
var effectiveNsgId = useExistingNetwork ? '' : nsg.outputs.nsgId

module vmDc 'modules/vm-dc.bicep' = {
  name: 'vm-dc-deployment'
  scope: rg
  params: {
    location: location
    customerName: customerName
    vmSize: vmSizeDc
    adminUsername: adminUsername
    adminPassword: adminPassword
    subnetId: subnetIdServer
    nsgId: effectiveNsgId
    vmNameOverride: dcVmNameOverride
    nicNameOverride: dcNicNameOverride
    diskNameOverride: dcDiskNameOverride
    useDynamicIp: useExistingNetwork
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
    subnetId: subnetIdClient
    nsgId: effectiveNsgId
    vmNameOverride: clientVmNameOverride
    nicNameOverride: clientNicNameOverride
    diskNameOverride: clientDiskNameOverride
    useDynamicIp: useExistingNetwork
  }
}

output resourceGroupName string = resourceGroupName
output dcVmName string = vmDc.outputs.vmName
output clientVmName string = vmClient.outputs.vmName
output dcPrivateIp string = vmDc.outputs.privateIp
output clientPrivateIp string = vmClient.outputs.privateIp
output domainName string = domainName
output domainNetbios string = domainNetbios
output testUserCount int = testUserCount
output mfaForAll bool = mfaForAll
output adminSessionHours int = adminSessionHours
output userSessionHours int = userSessionHours
