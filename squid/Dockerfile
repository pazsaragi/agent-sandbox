FROM ubuntu:22.04

RUN apt-get update && apt-get install -y --no-install-recommends \
        squid \
        squid-openssl \
    && rm -rf /var/lib/apt/lists/*

COPY squid.conf /etc/squid/squid.conf

# Squid needs a cache dir initialised before first run
RUN squid -N -z 2>/dev/null || true

EXPOSE 3128

CMD ["squid", "-NYC", "--foreground"]
