param location string
param customerName string
param nsgNameOverride string = ''

var nsgName = empty(nsgNameOverride) ? 'nsg-${customerName}-lab' : nsgNameOverride

resource nsg 'Microsoft.Network/networkSecurityGroups@2023-09-01' = {
  name: nsgName
  location: location
  properties: {
    securityRules: [
      {
        name: 'AllowAzurePlatformRdpInbound'
        properties: {
          priority: 900
          protocol: 'Tcp'
          access: 'Allow'
          direction: 'Inbound'
          sourceAddressPrefix: '168.63.129.16'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '3389'
        }
      }
      {
        // RDP nur via JIT - Regel wird durch Defender for Cloud dynamisch befüllt
        name: 'DenyRdpInbound'
        properties: {
          priority: 1000
          protocol: 'Tcp'
          access: 'Deny'
          direction: 'Inbound'
          sourceAddressPrefix: '*'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '3389'
        }
      }
      {
        name: 'AllowVnetInbound'
        properties: {
          priority: 2000
          protocol: '*'
          access: 'Allow'
          direction: 'Inbound'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: 'VirtualNetwork'
          destinationPortRange: '*'
        }
      }
    ]
  }
}

output nsgId string = nsg.id
