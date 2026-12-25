mod m0 {
    #[allow(unused_imports)]
    use chelek_chain::action::{ASKS_DEFAULT, Action, Opened, after_a_beat, asks_within, enter, keep_in, keeper, open, open_behind, step_aside, take_asks_cap};
}

mod m1 {
    #[allow(unused_imports)]
    use chelek_chain::ahead::{HEADER_FIELDS, header_of};
}

mod m2 {
    #[allow(unused_imports)]
    use chelek_chain::endpoints::{distinct_places, each_chain, every, until_enough};
}

mod m3 {
    #[allow(unused_imports)]
    use chelek_chain::oneread::{OneRead};
}

mod m4 {
    #[allow(unused_imports)]
    use chelek_chain::patience::{ask, within};
}

mod m5 {
    #[allow(unused_imports)]
    use chelek_chain::rest::{KeysFileBad, NotABase, Service, base_of, file_gives, hold_file_keys, hold_keys, keys_file, keys_from, lane, of_lane, service_key};
}

mod m6 {
    #[allow(unused_imports)]
    use chelek_chain::revoke::{Sites};
}

mod m7 {
    #[allow(unused_imports)]
    use chelek_chain::rlp::{Item, bytes, decode_all, list, quantity};
}

mod m8 {
    #[allow(unused_imports)]
    use chelek_chain::rpc::{Broke, Endpoint, NotAnEndpoint, Trouble, endpoint_spec, proxy_credentials_of};
}

mod m9 {
    #[allow(unused_imports)]
    use chelek_chain::said::{Refusal, refusal, refusal_of, reverted};
}

mod m10 {
    #[allow(unused_imports)]
    use chelek_chain::scan::{Asked, NoticesFor, Pick, Refusal, candidates_in, endpoint_serves};
}

mod m11 {
    #[allow(unused_imports)]
    use chelek_chain::send::{DATA_FEE_ORACLE, Fees, limit_for};
}

mod m12 {
    #[allow(unused_imports)]
    use chelek_chain::settled::{Keep, Unkept, unkept};
}

mod m13 {
    #[allow(unused_imports)]
    use chelek_chain::wire::{Body, W, parse};
}

mod m14 {
    #[allow(unused_imports)]
    use chelek_net::keep::{close_down, open_up};
}

mod m15 {
    #[allow(unused_imports)]
    use chelek_net::{Ask, Fail, Limits, Line, NotAnAddress, Pull, SLICE, Scheme, Target, USER_AGENT, drive_trust_root, exchange, exchange_sent, get, line, parse, post, post_json, pull, pull_headed, read_address, sayable};
}

mod m16 {
    #[allow(unused_imports)]
    use chelek_net::pac::{PacTrouble};
}

mod m17 {
    #[allow(unused_imports)]
    use chelek_net::route::{Auth, Choice, Kind, NotAProxy, Proxy, Reading, Script, Secret, Way, follow_the_terminal, proxy_of, proxy_text_shown, read_choice, script_trouble_last};
}

mod m18 {
    #[allow(unused_imports)]
    use chelek_send::agree::{Scan, scan_picked};
}

mod m19 {
    #[allow(unused_imports)]
    use chelek_send::batch::{funds_check};
}

mod m20 {
    #[allow(unused_imports)]
    use chelek_send::checked::{DIR, FailSaid, Logs, Plain, Room, Sealed, audit_file, is_logs};
}

mod m21 {
    #[allow(unused_imports)]
    use chelek_send::{Bare, Code, Trouble, Why, node_said};
}

mod m22 {
    #[allow(unused_imports)]
    use chelek_send::node::{AsHeld, Endpoint, FEE_FACTS, Got, Https, IndexTable, Kind, Layer, MAX_HEAD_LAG, NodeAddr, Reading, SEND_BACKOFF, Said, TIP_FACTS, TX_FACTS, Wire, address_said, ask, ask_call, ask_named, balance, endpoint_at, fee_reading, forget_serving, head_block, head_time, index_table, log_index_in_use, log_indexes_of, read_index_table, read_index_table_by_default, route_of, said, said_trouble, say_layers, serving, settings_nodes, take_machine_route, tx_as_held, tx_known, wei, written_of};
}

mod m23 {
    #[allow(unused_imports)]
    use chelek_chain::endpoints::{Each, Got};
}

mod m24 {
    #[allow(unused_imports)]
    use chelek_chain::ask::{BODY_SEP, asked, asks_out, call_one_raw, call_one_raw_once, split};
}

mod m25 {
    #[allow(unused_imports)]
    use chelek_chain::gas::{price, suggested_fees};
}

mod m26 {
    #[allow(unused_imports)]
    use chelek_chain::{json_in, mark};
}

mod m27 {
    #[allow(unused_imports)]
    use chelek_chain::read::{Agreement, LogAsk, Reading, ahead_balances, ahead_calls, ahead_receipts, all, asked_until, balance, block_by_number, call, chain_guard, code, forget_checked, height, holds_ahead, logs_asked_whole, read_agreed, storage_proof, together, transaction};
}

mod m28 {
    #[allow(unused_imports)]
    use chelek_chain::recall::{Recall, Store, current, outside, traced, within};
}

mod m29 {
    #[allow(unused_imports)]
    use chelek_chain::seam::{BENCH_CHAIN_ID, M_GET_BLOCK, M_GET_RECEIPT, M_GET_TX, NodeAt, TAG_LATEST, TRACES_IN_FLIGHT, Upto, address_ok, node_at, parse_url, read_big_decimal, read_quantity};
}

mod m30 {
    #[allow(unused_imports)]
    use chelek_chain::sending::{pending_nonce, row_on_host, settled_nonce};
}

mod m31 {
    #[allow(unused_imports)]
    use chelek_chain::table::{Indexes, Kin, Table};
}

mod m32 {
    #[allow(unused_imports)]
    use chelek_chain::task::{entry};
}

mod m33 {
    #[allow(unused_imports)]
    use chelek_chain::transport::{Auto, Http, Transport, choice_of, choice_word, set_way};
}

mod m34 {
    #[allow(unused_imports)]
    use chelek_chain::endpoints::{Table, Each, Got};
}

mod m35 {
    #[allow(unused_imports)]
    use chelek_chain::rpc::{NotAnAddress, PacTrouble, follow_the_terminal, read_address, script_trouble_last};
}

mod m36 {
    #[allow(unused_imports)]
    use chelek_net::{Auth, Choice, Kind, NotAProxy, PacTrouble, Proxy, Reading, Script, Secret, Way, close_down, follow_the_terminal, open_up, proxy_of, proxy_text_shown, read_choice};
}

mod m37 {
    #[allow(unused_imports)]
    use chelek_send::node::{OneRead, Refusal, refusal_of};
}

use chelek::json::Value;
use chelek_seal::ground::Ground;

#[test]
fn the_names_carried_files_read_are_here_under_the_paths_they_write() {
    assert_eq!(chelek_send::node::FEE_FACTS, ["baseFeePerGas", "number", "timestamp"]);
    assert_eq!(chelek_send::node::TX_FACTS.len(), 5);
    assert_eq!(chelek_send::Code::ALL.len(), 49);
    assert_eq!((chelek_send::node::MAX_HEAD_LAG, chelek_net::USER_AGENT), (64, "ZIKARON"));
    assert_eq!(chelek_chain::send::limit_for(150_000), 225_000);
}

#[test]
fn a_question_given_in_this_house_s_values_is_asked_as_it_is() {
    let v = Value::Obj(vec![("a".into(), Value::Arr(vec![Value::Int(u64::MAX), Value::Null, Value::Bool(true), Value::Str("甲".into())]))]);
    assert_eq!(chelek_chain::ask::core_of(&chelek_chain::ask::zk_of(&v)), v);
    assert!(chelek_send::node::ask(&[], "eth_blockNumber", &Value::Arr(Vec::new())).is_err());
    assert!(chelek_send::node::settings_nodes(&Ground::default()).is_empty());
}
