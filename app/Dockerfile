FROM node:22-alpine
WORKDIR /app
COPY server.js .

ARG APP_VERSION=0.0.0
ARG UI_VARIANT=default
ARG FAIL_RATE=0
ARG BROKEN_HEALTH=false
ENV APP_VERSION=${APP_VERSION} UI_VARIANT=${UI_VARIANT} FAIL_RATE=${FAIL_RATE} BROKEN_HEALTH=${BROKEN_HEALTH}

USER node
EXPOSE 8080
HEALTHCHECK --interval=2s --timeout=1s --start-period=1s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/health > /dev/null || exit 1
CMD ["node", "server.js"]
