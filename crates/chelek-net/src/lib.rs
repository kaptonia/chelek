#![forbid(unsafe_code)]

pub use zikaron_net::{
    close_down, drive_trust_root, exchange, exchange_sent, follow_the_terminal, get, is_loopback, line, open_up, parse, place_key, post, post_json, proxy_of, proxy_text_shown, pull, pull_headed, read_address, read_choice, sayable, script_trouble_last, set_choice, Answer, Ask, Auth,
    Choice, Fail, Kind, Limits, Line, NotAProxy, NotAnAddress, PacTrouble, Proxy, Pull, Reading, Scheme, Script, Secret, SystemProxies, Target, Way, SLICE, USER_AGENT,
};

pub mod keep {
    pub use zikaron_net::{close_down, open_up};
}

pub mod pac {
    pub use zikaron_net::PacTrouble;
}

pub mod route {
    pub use zikaron_net::{follow_the_terminal, proxy_of, proxy_text_shown, read_choice, script_trouble_last, Auth, Choice, Kind, NotAProxy, Proxy, Reading, Script, Secret, Way};
}
