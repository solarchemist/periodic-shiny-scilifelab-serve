# Base image
# https://rocker-project.org/images/versioned/shiny.html
FROM rocker/shiny:4.5.0

# General updates
# + Set DEBIAN_FRONTEND=noninteractive to prevent some packages from prompting interactive input
#   (tzdata for example), which leads to indefinite waiting for an user input
# + Run apt update before the install command to fetch the current package lists
# + apt install with -y to prevent apt from asking you if you *really* want to install the packages
# + rm -rf /var/lib/apt/lists/* after the install command in order ot prevent the cached apt lists
#   (which are fetched by apt update) from ending up in the container image
# + All of that in one command joined by && in order to prevent docker from building separate
#   layers for each part of the command (and to prevent it from first storing /var/lib/apt/lists
#   in one layer and then delete it in another layer)
# https://techoverflow.net/2021/01/13/how-to-use-apt-install-correctly-in-your-dockerfile
RUN apt-get update && \
    apt-get upgrade -y && \
    apt-get install -y git libxml2-dev libmagick++-dev libssl-dev libharfbuzz-dev libfribidi-dev && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Install yq
# Will cheat a little here and forego the proper way to save some time
# by simply copying the binary already installed on the build system
# which was installed from Github (v4.53.2 compared to 3.1.0 in Ubuntu repos)
COPY ./assets/yq-v4.53.2 /usr/bin/yq

# Copy the app, data and scripts (exclude renv and direnv)
RUN rm -rf /srv/shiny-server/*
# but please don't copy direnv or renv to the container, it seems they just
# break the app
# Also, why does Docker syntax make it so hard to copy files/folders while
# maintaining the folder structure...?
# COPY ./sources /srv/shiny-server/sources
# COPY ./app.R /srv/shiny-server/
# There's apparently an exclude flag
# https://stackoverflow.com/a/78110854
COPY --exclude=assets --exclude=bin --exclude=.git --exclude=renv --exclude=.Rproj.user --exclude=.envrc --exclude=.gitignore --exclude=Dockerfile --exclude=renv.lock --exclude=.Rprofile --exclude=*.Rproj ./ /srv/shiny-server/

# Install R packages
# I consciously choose NOT to use renv inside the Docker container
# As we have seen, even when properly isolating the renv tree (renv::isolate)
# renv package installation runs into problems with httpuv which requires libuv
# which can for unclear reasons not be installed.
RUN Rscript -e 'setwd("/srv/shiny-server"); source("app-deps.R"); lapply(pkg_deps, install.packages, character.only = TRUE)'

# Ensure that the expected user is present in the container
RUN if id shiny &>/dev/null && [ "$(id -u shiny)" -ne 999 ]; then \
        userdel -r shiny; \
        id -u 999 &>/dev/null && userdel -r "$(id -un 999)"; \
    fi; \
    useradd -u 999 -m -s /bin/bash shiny; \
    chown -R shiny:shiny /srv/shiny-server/ /var/lib/shiny-server/ /var/log/shiny-server/

# Other settings
USER shiny
EXPOSE 3838

CMD ["/usr/bin/shiny-server"]
