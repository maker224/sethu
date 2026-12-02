//! Per-device self-signed certificate and mutually authenticated QUIC config.
//!
//! The device id lives in a `sethu:<id>` URI SAN. Each side verifies that the
//! other side's certificate carries the id it expects from pairing, so an
//! impostor cannot join a room even if it can reach the signaling server.

use anyhow::{Context, Result};
use quinn::{ClientConfig, ServerConfig, VarInt};
use rcgen::{CertificateParams, KeyPair, SanType};
use rustls::{
    client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier},
    pki_types::{CertificateDer, PrivateKeyDer, ServerName, UnixTime},
    server::danger::{ClientCertVerified, ClientCertVerifier},
    DistinguishedName, DigitallySignedStruct, Error as TlsError, SignatureScheme,
};
use sethu_core::identity::DeviceId;
use std::{path::Path, sync::Arc, time::Duration};

pub const ALPN: &[u8] = b"sethu/1";

/// Load (or create) this device's certificate and private key.
pub fn load_identity(cert_path: &Path, key_path: &Path, id: DeviceId) -> Result<(CertificateDer<'static>, PrivateKeyDer<'static>)> {
    if cert_path.exists() && key_path.exists() {
        let cert = std::fs::read(cert_path).context("reading certificate")?;
        let key = std::fs::read(key_path).context("reading private key")?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = std::fs::set_permissions(key_path, std::fs::Permissions::from_mode(0o600));
        }
        return Ok((
            CertificateDer::from(cert),
            PrivateKeyDer::Pkcs8(key.into()),
        ));
    }

    let key_pair = KeyPair::generate().context("generating key pair")?;
    let mut params = CertificateParams::default();
    params.subject_alt_names = vec![SanType::URI(
        id.san_uri().try_into().context("building certificate SAN")?,
    )];
    let cert = params
        .self_signed(&key_pair)
        .context("signing device certificate")?;

    std::fs::write(cert_path, cert.der().as_ref())?;
    std::fs::write(key_path, key_pair.serialize_der())?;
    // Keep the private key private; otherwise other OS users can impersonate us.
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(key_path, std::fs::Permissions::from_mode(0o600));
    }

    Ok((
        cert.der().clone(),
        PrivateKeyDer::Pkcs8(key_pair.serialize_der().into()),
    ))
}

/// Build QUIC configs. `expected` pins a single peer when known; `None`
/// accepts any certificate carrying a valid `sethu:<id>` SAN. The application
/// still checks the peer's `Hello` id against the id returned by pairing.
pub fn quic_configs(
    cert: CertificateDer<'static>,
    key: PrivateKeyDer<'static>,
    expected: Option<DeviceId>,
) -> Result<(ClientConfig, ServerConfig)> {
    let provider = Arc::new(rustls::crypto::ring::default_provider());

    let mut client_tls = rustls::ClientConfig::builder_with_provider(provider.clone())
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .dangerous()
        .with_custom_certificate_verifier(Arc::new(PeerVerifier { expected }))
        .with_client_auth_cert(vec![cert.clone()], key.clone_key())?;
    client_tls.alpn_protocols = vec![ALPN.to_vec()];
    let quic_client = quinn::crypto::rustls::QuicClientConfig::try_from(Arc::new(client_tls))
        .context("building QUIC client crypto")?;
    let mut client = ClientConfig::new(Arc::new(quic_client));
    client.transport_config(Arc::new(transport_config()));

    let mut server_tls = rustls::ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])?
        .with_client_cert_verifier(Arc::new(ClientVerifier { expected }))
        .with_single_cert(vec![cert], key)?;
    server_tls.alpn_protocols = vec![ALPN.to_vec()];
    let quic_server = quinn::crypto::rustls::QuicServerConfig::try_from(Arc::new(server_tls))
        .context("building QUIC server crypto")?;
    let mut server = ServerConfig::with_crypto(Arc::new(quic_server));
    server.transport = Arc::new(transport_config());

    Ok((client, server))
}

fn transport_config() -> quinn::TransportConfig {
    let mut config = quinn::TransportConfig::default();
    config
        .max_idle_timeout(Some(VarInt::from_u32(30_000).into()))
        .keep_alive_interval(Some(Duration::from_secs(10)))
        .max_concurrent_uni_streams(64u32.into());
    config
}

/// IA5String SANs are stored as plain ASCII in DER, so a byte scan is enough
/// here and avoids pulling an X.509 parser into the binary.
fn san_device_id(cert: &CertificateDer<'_>) -> Option<DeviceId> {
    let bytes = cert.as_ref();
    let prefix = b"sethu:";
    let mut start = 0;
    while start + prefix.len() + 32 <= bytes.len() {
        let window = &bytes[start..];
        let pos = window
            .windows(prefix.len())
            .position(|w| w == prefix)?;
        let begin = start + pos + prefix.len();
        let hex = std::str::from_utf8(&bytes[begin..begin + 32]).ok()?;
        if let Ok(id) = DeviceId::from_hex(hex) {
            return Some(id);
        }
        start = begin;
    }
    None
}

/// Read the authenticated peer id from a QUIC connection's client certificate.
pub fn peer_device_id(conn: &quinn::Connection) -> Option<DeviceId> {
    let identity = conn.peer_identity()?;
    let certs = identity.downcast_ref::<Vec<CertificateDer<'static>>>()?;
    certs.first().and_then(san_device_id)
}

fn has_san(cert: &CertificateDer<'_>, uri: &str) -> bool {
    let bytes = cert.as_ref();
    bytes
        .windows(uri.len())
        .any(|window| window == uri.as_bytes())
}

fn verify_signature(
    message: &[u8],
    cert: &CertificateDer<'_>,
    dss: &DigitallySignedStruct,
) -> Result<HandshakeSignatureValid, TlsError> {
    let provider = rustls::crypto::ring::default_provider();
    rustls::crypto::verify_tls13_signature(
        message,
        cert,
        dss,
        &provider.signature_verification_algorithms,
    )
}

#[derive(Debug)]
struct PeerVerifier {
    expected: Option<DeviceId>,
}

impl ServerCertVerifier for PeerVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, TlsError> {
        let ok = match self.expected {
            Some(id) => has_san(end_entity, &id.san_uri()),
            None => san_device_id(end_entity).is_some(),
        };
        if ok {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(TlsError::InvalidCertificate(
                rustls::CertificateError::BadEncoding,
            ))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        verify_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        verify_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        rustls::crypto::ring::default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}

#[derive(Debug)]
struct ClientVerifier {
    expected: Option<DeviceId>,
}

impl ClientCertVerifier for ClientVerifier {
    fn offer_client_auth(&self) -> bool {
        true
    }

    fn client_auth_mandatory(&self) -> bool {
        true
    }

    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }

    fn verify_client_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: UnixTime,
    ) -> Result<ClientCertVerified, TlsError> {
        let ok = match self.expected {
            Some(id) => has_san(end_entity, &id.san_uri()),
            None => san_device_id(end_entity).is_some(),
        };
        if ok {
            Ok(ClientCertVerified::assertion())
        } else {
            Err(TlsError::InvalidCertificate(
                rustls::CertificateError::BadEncoding,
            ))
        }
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        verify_signature(message, cert, dss)
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, TlsError> {
        verify_signature(message, cert, dss)
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        rustls::crypto::ring::default_provider()
            .signature_verification_algorithms
            .supported_schemes()
    }
}
