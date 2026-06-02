targetScope = 'subscription'

param workloadName string
param location string = 'westeurope'

param azureDevOpsOrganizationUrl string
param azureDevOpsPoolName string
param agentImageName string
param deployPlaceholder bool = false
param deployAgent bool = false

var mainRgName = 'rg-${workloadName}'

module mainRg 'br/public:avm/res/resources/resource-group:0.4.3' = {
  params: {
    name: mainRgName
    location: location
    enableTelemetry: false
  }
}

module logAnalyticsWorkspace 'br/public:avm/res/operational-insights/workspace:0.15.1' = {
  scope: resourceGroup(mainRgName)
  params: {
    name: 'law-${workloadName}'
    location: location
    enableTelemetry: false
  }
  dependsOn: [mainRg]
}

module managedIdentity 'br/public:avm/res/managed-identity/user-assigned-identity:0.5.1' = {
  scope: resourceGroup(mainRgName)
  params: {
    name: 'id-${workloadName}'
    location: location
    enableTelemetry: false
  }
  dependsOn: [mainRg]
}

module containerRegistry 'br/public:avm/res/container-registry/registry:0.12.1' = {
  scope: resourceGroup(mainRgName)
  params: {
    #disable-next-line BCP334
    name: 'cr${replace(replace(replace(workloadName, '-', ''), '_', ''), '.', '')}'
    location: location
    acrSku: 'Basic'
    publicNetworkAccess: 'Enabled'
    azureADAuthenticationAsArmPolicyStatus: 'enabled'
    networkRuleBypassOptions: 'AzureServices'
    networkRuleSetDefaultAction: 'Allow'
    acrAdminUserEnabled: false
    exportPolicyStatus: 'enabled'
    roleAssignments: [
      {
        principalId: managedIdentity.outputs.principalId
        roleDefinitionIdOrName: 'AcrPull'
      }
      {
        principalId: deployer().objectId
        roleDefinitionIdOrName: 'AcrPull'
      }
      {
        principalId: deployer().objectId
        roleDefinitionIdOrName: 'AcrPush'
      }
    ]
    enableTelemetry: false
  }
  dependsOn: [mainRg]
}

module containerAppsEnvironment 'br/public:avm/res/app/managed-environment:0.13.3' = {
  scope: resourceGroup(mainRgName)
  params: {
    name: 'cae-${workloadName}'
    location: location
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsWorkspaceResourceId: logAnalyticsWorkspace.outputs.resourceId
    }
    managedIdentities: {
      userAssignedResourceIds: [
        managedIdentity.outputs.resourceId
      ]
    }
    zoneRedundant: false
    enableTelemetry: false
  }
  dependsOn: [mainRg]
}

module placeholderJob 'br/public:avm/res/app/job:0.7.1' = if (deployPlaceholder) {
  scope: resourceGroup(mainRgName)
  params: {
    name: 'app-placeholder-job'
    managedIdentities: {
      userAssignedResourceIds: [
        managedIdentity.outputs.resourceId
      ]
    }
    registries: [
      {
        server: containerRegistry.outputs.loginServer
        identity: managedIdentity.outputs.resourceId
      }
    ]
    containers: [
      {
        name: 'placeholder'
        image: '${containerRegistry.outputs.loginServer}/${agentImageName}:latest'
        env: [
          {
            name: 'AZP_URL'
            value: azureDevOpsOrganizationUrl
          }
          {
            name: 'USRMI_ID'
            value: managedIdentity.outputs.clientId
          }
          {
            name: 'AZP_PLACEHOLDER'
            value: '1'
          }
          {
            name: 'AZP_POOL'
            value: azureDevOpsPoolName
          }
          {
            name: 'AZP_AGENT_NAME'
            value: 'placeholder'
          }
        ]
      }
    ]
    environmentResourceId: containerAppsEnvironment.outputs.resourceId
    triggerType: 'Manual'
    manualTriggerConfig: {
      parallelism: 1
      replicaCompletionCount: 1
    }
    enableTelemetry: false
  }
}

module containerAppAgent 'br/public:avm/res/app/job:0.7.1' = if (deployAgent) {
  scope: resourceGroup(mainRgName)
  params: {
    name: 'containerapps-agent'
    managedIdentities: {
      userAssignedResourceIds: [
        managedIdentity.outputs.resourceId
      ]
    }
    registries: [
      {
        server: containerRegistry.outputs.loginServer
        identity: managedIdentity.outputs.resourceId
      }
    ]
    containers: [
      {
        name: 'azure-pipelines'
        image: '${containerRegistry.outputs.loginServer}/${agentImageName}:latest'
        env: [
          {
            name: 'AZP_URL'
            value: azureDevOpsOrganizationUrl
          }
          {
            name: 'USRMI_ID'
            value: managedIdentity.outputs.clientId
          }
          {
            name: 'AZP_POOL'
            value: azureDevOpsPoolName
          }
        ]
      }
    ]
    environmentResourceId: containerAppsEnvironment.outputs.resourceId
    triggerType: 'Event'
    eventTriggerConfig: {
      scale: {
        minExecutions: 0
        maxExecutions: 10
        rules: [
          {
            name: 'azure-pipelines'
            type: 'azure-pipelines'
            identity: managedIdentity.outputs.resourceId
            metadata: {
              organizationURL: azureDevOpsOrganizationUrl
              poolName: azureDevOpsPoolName
              targetPipelinesQueueLength: '1'
            }
          }
        ]
      }
    }

    enableTelemetry: false
  }
  dependsOn: [mainRg]
}
