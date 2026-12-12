#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Drake Stapleton (AIEN / aien-dev)
# Ed25519 receipt signing and verification via OpenSSL 3 pkeyutl.

set -eu

usage() {
    echo "usage:"
    echo "  $0 --keygen <priv.pem> <pub.pem>"
    echo "  $0 --sign <priv.pem> <receipt.txt> <receipt.sig>"
    echo "  $0 --verify <pub.pem> <receipt.txt> <receipt.sig>"
    exit 2
}

if [ "$#" -lt 1 ]; then
    usage
fi

mode="$1"
shift

case "$mode" in
    --keygen)
        [ "$#" -eq 2 ] || usage
        priv="$1"
        pub="$2"
        openssl genpkey -algorithm Ed25519 -out "$priv"
        openssl pkey -in "$priv" -pubout -out "$pub"
        ;;
    --sign)
        [ "$#" -eq 3 ] || usage
        priv="$1"
        in_file="$2"
        sig_file="$3"
        openssl pkeyutl -sign -inkey "$priv" -rawin -in "$in_file" -out "$sig_file"
        ;;
    --verify)
        [ "$#" -eq 3 ] || usage
        pub="$1"
        in_file="$2"
        sig_file="$3"
        openssl pkeyutl -verify -pubin -inkey "$pub" -rawin -in "$in_file" -sigfile "$sig_file"
        ;;
    *)
        usage
        ;;
esac
