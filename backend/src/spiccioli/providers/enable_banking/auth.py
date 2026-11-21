"""Enable Banking authenticates every call with a JWT signed by the application's RSA key."""

import datetime as dt

import jwt

TOKEN_LIFETIME = dt.timedelta(hours=1)


def bearer_token(application_id: str, private_key_pem: str, now: dt.datetime) -> str:
    issued_at = int(now.timestamp())
    try:
        return jwt.encode(
            {
                "iss": "enablebanking.com",
                "aud": "api.enablebanking.com",
                "iat": issued_at,
                "exp": issued_at + int(TOKEN_LIFETIME.total_seconds()),
            },
            private_key_pem,
            algorithm="RS256",
            headers={"kid": application_id},
        )
    except (ValueError, TypeError, jwt.PyJWTError) as error:
        # never echo the key or the library's message, which may quote it
        raise ValueError("Enable Banking private key is not a valid RSA PEM key") from error
