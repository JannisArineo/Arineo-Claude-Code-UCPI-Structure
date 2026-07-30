param location string
param customerName string
param vmSize string
param adminUsername string
@secure()
param adminPassword string
param subnetId string
param nsgId string = ''
param vmNameOverride string = ''
param nicNameOverride string = ''
param diskNameOverride string = ''
param useDynamicIp bool = false

// Wenn vmNameOverride gesetzt ist (z.B. 'sae-weu-vm-dc1-workday-test'), werden NIC/Disk
// automatisch im selben Namensschema abgeleitet ('sae-weu-nic-dc1-...', 'sae-weu-disk-dc1-...'),
// damit der Praefix ueberall greift, ohne dass jedes Mal ein eigener Override noetig ist.
// nicNameOverride/diskNameOverride bleiben als expliziter Fallback verfuegbar, falls das
// Namensschema doch mal abweicht.
var vmName = empty(vmNameOverride) ? 'vm-dc-${customerName}' : vmNameOverride
var derivedNicName = empty(vmNameOverride) ? 'nic-dc-${customerName}' : replace(vmNameOverride, 'vm-', 'nic-')
var derivedDiskName = empty(vmNameOverride) ? 'disk-dc-${customerName}' : replace(vmNameOverride, 'vm-', 'disk-')
var nicName = empty(nicNameOverride) ? derivedNicName : nicNameOverride
var osDiskName = empty(diskNameOverride) ? derivedDiskName : diskNameOverride

resource nic 'Microsoft.Network/networkInterfaces@2023-09-01' = {
  name: nicName
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: useDynamicIp ? {
          privateIPAllocationMethod: 'Dynamic'
          subnet: {
            id: subnetId
          }
        } : {
          privateIPAllocationMethod: 'Static'
          privateIPAddress: '10.100.0.10'
          subnet: {
            id: subnetId
          }
        }
      }
    ]
    networkSecurityGroup: empty(nsgId) ? null : {
      id: nsgId
    }
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2023-09-01' = {
  name: vmName
  location: location
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    osProfile: {
      computerName: 'dc01'
      adminUsername: adminUsername
      adminPassword: adminPassword
      windowsConfiguration: {
        enableAutomaticUpdates: false
        patchSettings: {
          patchMode: 'Manual'
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'MicrosoftWindowsServer'
        offer: 'WindowsServer'
        sku: '2022-datacenter-g2'
        version: 'latest'
      }
      osDisk: {
        name: osDiskName
        createOption: 'FromImage'
        managedDisk: {
          storageAccountType: 'StandardSSD_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
        }
      ]
    }
  }
}

output vmId string = vm.id
output vmName string = vm.name
output privateIp string = nic.properties.ipConfigurations[0].properties.privateIPAddress
