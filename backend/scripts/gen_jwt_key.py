"""Print a fresh RS256 private key as a single-line .env value (newlines escaped as \\n)."""

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
pem = key.private_bytes(
    serialization.Encoding.PEM,
    serialization.PrivateFormat.PKCS8,
    serialization.NoEncryption(),
).decode()
print('JWT_PRIVATE_KEY="' + pem.strip().replace("\n", "\\n") + '"')
