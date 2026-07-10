#!/bin/bash

while true; do
  curl -s -o /dev/null -w "%{http_code}\n" http://server:80
  sleep 2
done
