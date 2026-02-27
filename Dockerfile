FROM node:17-alpine

WORKDIR /usr/src/app
COPY package*.json ./
RUN npm ci

COPY build/ .
EXPOSE 80
CMD ["node", "index.js"]