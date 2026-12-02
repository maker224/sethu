fn main() {
    println!("start");
    let start = std::time::Instant::now();
    let mut out = vec!["127.0.0.1:0".to_string()];
    if let Ok(interfaces) = if_addrs::get_if_addrs() {
        for interface in interfaces {
            let ip = interface.addr.ip();
            match ip {
                std::net::IpAddr::V4(ip) if !ip.is_loopback() && !ip.is_link_local() => {
                    out.push(format!("{ip}:0"));
                }
                std::net::IpAddr::V6(ip) if !ip.is_loopback() => {
                    out.push(format!("[{ip}]:0"));
                }
                _ => {}
            }
        }
    }
    println!("elapsed {:?} addrs {:?}", start.elapsed(), out);
}
