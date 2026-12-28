FROM ubuntu:noble

# Packages our scripts use:
#   curl + ca-certificates  download the price files over https (collect.sh)
#   jq                      write dataset.csv and findings.json
#   gawk                    read the fields out of the XML (normalise.sh)
#   tzdata                  convert Israel time to UTC; without it the times would be wrong
RUN apt-get update && apt-get install -y \
    curl \
    ca-certificates \
    jq \
    gawk \
    tzdata \
    && apt-get clean

WORKDIR /app

# The price portal publishes its times in Israel time
ENV TZ=Asia/Jerusalem

# Copy the scripts and the samples collected so far
COPY bin/ /app/bin/
COPY raw/ /app/raw/

RUN chmod +x /app/bin/*.sh

# Collect today's sample, build dataset.csv, then write findings.json
CMD ./bin/collect.sh && ./bin/normalise.sh && ./bin/analyse.sh
