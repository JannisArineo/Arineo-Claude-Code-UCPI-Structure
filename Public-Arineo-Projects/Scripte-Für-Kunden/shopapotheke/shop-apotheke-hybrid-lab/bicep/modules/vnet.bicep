param location string
param customerName string
param vnetNameOverride string = ''

var vnetName = empty(vnetNameOverride) ? 'vnet-${customerName}-lab' : vnetNameOverride
var subnetName = 'snet-ad-${customerName}'

resource vnet 'Microsoft.Network/virtualNetworks@2023-09-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: ['10.100.0.0/24']
    }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.100.0.0/24'
        }
      }
    ]
  }
}

output vnetId string = vnet.id
output subnetId string = vnet.properties.subnets[0].id
output vnetName string = vnetName
