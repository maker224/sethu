fn main() {
    println!("calling get_if_addrs");
    let start = std::time::Instant::now();
    let result = if_addrs::get_if_addrs();
    println!("elapsed {:?} result {:?}", start.elapsed(), result.map(|v| v.len()));
}
