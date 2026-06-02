FROM mcr.microsoft.com/dotnet/sdk:10.0
ENV TARGETARCH="linux-x64"

RUN apt update && \
  apt upgrade -y && \
  apt install -y curl git jq libicu74

SHELL ["/bin/bash", "-eo", "pipefail", "-c"]

# Install Azure CLI
RUN curl -sL https://aka.ms/InstallAzureCLIDeb | bash

# Fix CVE-2026-44431, CVE-2026-44432: urllib3 < 2.7.0 in Azure CLI bundled Python
RUN [ -x /opt/az/bin/python3 ] \
      && /opt/az/bin/python3 -m pip install --quiet --upgrade "urllib3>=2.7.0" \
      || pip3 install --quiet --upgrade "urllib3>=2.7.0" --break-system-packages

WORKDIR /azp/

COPY ./start.sh ./
RUN chmod +x ./start.sh

# Create agent user and set up home directory
RUN useradd -m -d /home/agent agent
RUN chown -R agent:agent /azp /home/agent

USER agent
# Another option is to run the agent as root.
# ENV AGENT_ALLOW_RUNASROOT="true"

# Install Bicep as the agent user so it lands in /home/agent/.azure/bin/
RUN az bicep install && az bicep version

ENTRYPOINT [ "./start.sh" ]