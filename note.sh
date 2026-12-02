add info to readme
qorechaind tx erc20 convert-coin 2000000erc20:0x4604e7E45b2ecdbfbDc157103f5B2b62cb16451A --from $D --chain-id qorechain-diana --gas 700000 --fees 70000uqor --generate-only > tx1.json

qorechaind tx pqc cosign tx1.json --from deployer --pqc-key deployer-pq --chain-id qorechain-diana --node $N -y 

so users know they need to cosign the transaction with their pqc key after generating it.
and convert their coins to erc20


PK=$(qorechaind query pqc account qor1686qxfpe9w30cyvykawu46g8ey3jdmuwrw46mq --node $N -o json | python3 -c 'import sys,json,base64;print(base64.b64decode(json.load(sys.stdin)["public_key"]).hex())')
SK=$(tr -d '\n' < ~/.qorechaind/pqc/deployer-pq.dilithium)
echo "sessionStorage.setItem('umbra:pqc-keys', JSON.stringify({'0xd1f40324392ba2fc1184b75dcae907c92326ef8e': {pk:'0x$PK', sk:'0x$SK'}}))" | clip.exe


Yes, you can use the QoreX wallet on the QoreChain testnet (network ID: qorechain-diana, EVM chain ID: 9800). ⁠

info how users can switch to testnet mode in the QoreX wallet:
To enable testnet mode:

Mobile App: Open Settings and toggle on Use testnet (developers). ⁠
Browser Extension: Tap the version number at the bottom of the popup seven times to reveal Developer mode, then select Switch to testnet (diana).