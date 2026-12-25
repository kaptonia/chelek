fn main() {
    use std::io::Write;
    let _ = std::io::stdout().write_all(&chelek_literals::registry::family_json());
}
