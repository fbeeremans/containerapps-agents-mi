using 'main.bicep'

param location = 'northeurope'
param workloadName = 'containerapps-agent'

param azureDevOpsOrganizationUrl = 'https://dev.azure.com/[YOUR_ORGANIZATION]'
param azureDevOpsPoolName = 'containerapps-agents'
param agentImageName = 'azure-pipelines-agent'
