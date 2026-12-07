FROM node:24-alpine
WORKDIR /app
COPY --chown=node:node server.mjs .
RUN mkdir -p /home/node/.knockback-relay && chown node:node /home/node/.knockback-relay
ENV KNOCKBACK_RELAY_HOST=0.0.0.0
USER node
EXPOSE 47819
CMD ["node", "server.mjs"]
