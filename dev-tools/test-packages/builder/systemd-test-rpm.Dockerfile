# Minimal systemd-enabled RPM-based image for RPM package tests, booted with
# /sbin/init. Built from AWS ECR Public to avoid Docker Hub unauthenticated
# pull-rate limits on CodeBuild runners.
FROM public.ecr.aws/amazonlinux/amazonlinux:2023

ENV container=docker

# findutils provides xargs, which use_node needs to read node.options.
RUN dnf install -y \
        systemd \
        findutils \
        libcap \
        shadow-utils \
        procps-ng && \
    dnf clean all && \
    # Drop units that are pointless (and slow/noisy) inside a container.
    rm -f /usr/lib/systemd/system/systemd-update-utmp* \
          /usr/lib/systemd/system/sysinit.target.wants/systemd-firstboot.service

STOPSIGNAL SIGRTMIN+3

CMD ["/sbin/init"]
