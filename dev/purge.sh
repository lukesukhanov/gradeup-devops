#!/bin/bash

docker stop gradeup-redis gradeup-keycloak gradeup-nginx
docker rm -f gradeup-postgres gradeup-redis gradeup-keycloak gradeup-nginx gradeup-minio gradeup-minio-init
docker rmi gradeup-redis gradeup-keycloak gradeup-nginx
