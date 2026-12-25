use chelek_literals::contract;
use chelek_literals::refusal::{entries, entry, layer, layer_at, sources, through, Door, House, Layer};

const READ_OFF_THE_SOURCES: [(&str, House, usize, &str); 73] = [
    ("AfterDeadline", House::Company, 1, "object"),
    ("AfterExpiry", House::Company, 2, "executeProposal finalize"),
    ("AlreadyAffirmed", House::Company, 1, "affirm"),
    ("AlreadyFounded", House::Company, 1, "found"),
    ("AlreadyRecorded", House::Copies, 1, "record"),
    ("ApproveFailed", House::Wallet, 1, "allow"),
    ("BadBid", House::Book, 4, "bid bidAcross subscribe subscribeAcross"),
    ("BadCall", House::Company, 1, "propose"),
    ("BadHolders", House::Company, 1, "found"),
    ("BadIssue", House::Company, 2, "executeProposal propose"),
    ("BadList", House::Book, 3, "bidAcross freeze subscribeAcross"),
    ("BadMask", House::Company, 2, "found setSchedule"),
    ("BadNote", House::Book, 1, "mint"),
    ("BadOffset", House::Company, 2, "found setSchedule"),
    ("BadPayer", House::Book, 4, "bid bidAcross subscribe subscribeAcross"),
    ("BadProposal", House::Company, 1, "propose"),
    ("BadReceipt", House::Book, 3, "collect mint release"),
    ("BadRetention", House::Company, 1, "setRetention"),
    ("BadSale", House::Book, 2, "sell sellAcross"),
    ("BadSeats", House::Company, 6, "executeProposal holdSeats releaseSeats transferSeats transferSeatsFrom withdrawUpTo"),
    ("BadWindow", House::Company, 3, "attentionDeadline* found propose setSchedule walk*"),
    ("BeforeDeadline", House::Company, 2, "executeProposal finalize"),
    ("Bound", House::Wallet, 1, "init"),
    ("Bound", House::Ledger, 1, "init"),
    ("CallFailed", House::Company, 1, "executeProposal"),
    ("Closed", House::Company, 2, "executeProposal propose"),
    ("Held", House::Company, 2, "executeProposal finalize"),
    ("ManagerGone", House::Company, 2, "executeProposal finalize"),
    ("ManagerStructural", House::Company, 1, "propose"),
    ("NoMajority", House::Company, 2, "executeProposal finalize"),
    ("NoProposal", House::Company, 5, "affirm affirmersOf* callsOf* consentIssue executeProposal finalize hasAffirmed* issueOf* object proposalOf* seatsAtPosting*"),
    ("NotAdmitted", House::Book, 5, "bid bidAcross freeze subscribe subscribeAcross"),
    ("NotAlone", House::Book, 2, "mint sell"),
    ("NotBook", House::Book, 13, "bid bidAcross collect freeze mint release sell sellAcross subscribe subscribeAcross thaw unlock withdraw"),
    ("NotCompany", House::Book, 1, "open"),
    ("NotCompany", House::Wallet, 4, "allow fund pay pull"),
    ("NotCompany", House::Ledger, 1, "pay"),
    ("NotCurrent", House::Company, 14, "acceptFunding affirm approveSeats bindWallet consentIssue dismiss executeProposal holdSeats object objectUpstream propose releaseSeats transferSeats transferSeatsFrom"),
    ("NotCurrent", House::Book, 7, "bid bidAcross freeze sell sellAcross subscribe subscribeAcross"),
    ("NotFounded", House::Company, 20, "acceptFunding affirm approveSeats attentionDeadline* bindWallet book consentIssue dismiss executeProposal finalize holdSeats object objectUpstream propose releaseSeats rescue transferSeats transferSeatsFrom walk* withdraw withdrawFor withdrawUpTo"),
    ("NothingSold", House::Book, 1, "sell"),
    ("NotHolder", House::Company, 4, "affirm dismiss object objectUpstream"),
    ("NotHolder", House::Wallet, 1, "sweep"),
    ("NotLive", House::Book, 5, "collect mint release thaw unlock"),
    ("NotLogic", House::Book, 2, "init open"),
    ("NotPayer", House::Company, 1, "executeProposal"),
    ("NotPaying", House::Ledger, 1, "pay"),
    ("NotPending", House::Company, 5, "affirm consentIssue executeProposal finalize object"),
    ("NotPoster", House::Company, 1, "propose"),
    ("NotPulling", House::Wallet, 1, "pull"),
    ("NotRecorded", House::Copies, 1, "strike"),
    ("NotSelf", House::Company, 4, "appoint setRetention setSchedule setSuccessor"),
    ("NotWithdrawable", House::Book, 1, "withdraw"),
    ("OpenFailed", House::Book, 1, "open"),
    ("OrganFailed", House::Company, 3, "attentionDeadline* calendarBound* found propose setSchedule walk*"),
    ("OwnChain", House::Copies, 1, "record"),
    ("PullFailed", House::Company, 1, "executeProposal"),
    ("PullFailed", House::Book, 4, "bid bidAcross subscribe subscribeAcross"),
    ("PullFailed", House::Wallet, 1, "pull"),
    ("Reentered", House::Company, 21, "acceptFunding affirm approveSeats bindWallet book consentIssue dismiss executeProposal finalize found holdSeats object objectUpstream propose releaseSeats rescue transferSeats transferSeatsFrom withdraw withdrawFor withdrawUpTo"),
    ("Reentered", House::Book, 14, "bid bidAcross collect freeze mint open release sell sellAcross subscribe subscribeAcross thaw unlock withdraw"),
    ("SeatsChanged", House::Company, 2, "executeProposal finalize"),
    ("SeatsNotApproved", House::Company, 2, "holdSeats transferSeatsFrom"),
    ("SuccessorSet_", House::Company, 1, "setSuccessor"),
    ("TooEarly", House::Book, 4, "collect mint thaw unlock"),
    ("TooLate", House::Book, 4, "collect freeze mint release"),
    ("TransferFailed", House::Company, 1, "rescue"),
    ("TransferFailed", House::Book, 6, "collect mint release sell unlock withdraw"),
    ("TransferFailed", House::Wallet, 2, "pay sweep"),
    ("TransferFailed", House::Ledger, 1, "pay"),
    ("WrongAddress", House::Company, 1, "found"),
    ("ZeroAddress", House::Company, 7, "appoint approveSeats bindWallet releaseSeats setSuccessor transferSeats transferSeatsFrom"),
    ("ZeroCopy", House::Copies, 1, "record"),
];

#[test]
fn every_refusal_s_entries_are_the_ones_a_person_read_off_the_sources() {
    for (name, house, writes, list) in READ_OFF_THE_SOURCES {
        let mut want: Vec<(&str, bool)> = list.split(' ').map(|e| (e.trim_end_matches('*'), !e.ends_with('*'))).collect();
        let mut got: Vec<(&str, bool)> = entries().iter().filter(|e| e.door.house == house && e.own.contains(&name)).map(|e| (e.door.entry, e.writes)).collect();
        (want.sort_unstable(), got.sort_unstable());
        assert_eq!(got, want, "{name} at {house:?}: victim: one told the wrong contract refused");
        assert_eq!(got.iter().filter(|(_, w)| *w).count(), writes, "{name}");
    }
    let mut pairs: Vec<(&str, House)> = entries().iter().flat_map(|e| e.own.iter().map(|n| (*n, e.door.house))).collect();
    pairs.sort_unstable();
    pairs.dedup();
    assert_eq!(pairs.len(), READ_OFF_THE_SOURCES.len());
}

#[test]
fn the_write_entries_are_fifty_two_and_each_contract_s_share_is_the_table_s() {
    let of = |h: House| entries().iter().filter(|e| e.door.house == h && e.writes).count();
    assert_eq!(House::ALL.map(of), [25, 6, 2, 15, 0, 2, 2]);
}

#[test]
fn a_refusal_that_comes_up_from_another_contract_names_where_it_may_come_from() {
    let from = |h, e, n| sources(h, e, n).into_iter().map(|d| (d.house, d.entry)).collect::<Vec<_>>();
    use House::{Book, Company, Ledger, Wallet};
    assert_eq!(from(Company, "objectUpstream", "AfterDeadline"), [(Company, "object")]);
    assert_eq!(from(Company, "objectUpstream", "NotCurrent"), [(Company, "object"), (Company, "objectUpstream")], "victim: one told to change keys when it is the company below that handed its record on");
    assert_eq!(from(Company, "executeProposal", "PullFailed"), [(Company, "executeProposal"), (Wallet, "pull")]);
    assert_eq!(from(Company, "executeProposal", "TransferFailed"), [(Ledger, "pay")]);
    assert_eq!(from(Book, "mint", "NoMajority"), [(Company, "executeProposal")]);
    assert_eq!(from(Book, "mint", "NoProposal"), [(Company, "callsOf"), (Company, "executeProposal"), (Company, "issueOf"), (Company, "proposalOf")]);
    assert_eq!(from(Book, "freeze", "BadSeats"), [(Company, "holdSeats")]);
    assert_eq!(from(Book, "thaw", "NotLive"), [(Book, "thaw")]);
    assert_eq!(from(Wallet, "fund", "NotCurrent"), [(Company, "acceptFunding")]);
    assert_eq!(from(Wallet, "sweep", "TransferFailed"), [(Wallet, "sweep")], "a sweep is never retained, so the ledger pays nothing inside it");
    assert_eq!(from(Company, "withdraw", "TransferFailed"), [(Ledger, "pay")]);
    assert!(from(Company, "affirm", "TooLate").is_empty());
    assert!(!through(Wallet, "sweep").contains(&Door { house: Ledger, entry: "pay" }));
}

#[test]
fn each_of_the_sixty_two_names_is_in_one_layer() {
    let of = |l: Layer| -> Vec<&str> { contract::names().into_iter().filter(|n| layer(n) == Some(l)).collect() };
    assert_eq!(of(Layer::Shell), ["CallFailed"]);
    assert_eq!(of(Layer::Founding), ["BadHolders", "BadMask", "BadOffset", "WrongAddress"]);
    assert_eq!(of(Layer::Proposal), ["BadCall", "BadProposal", "BadRetention"]);
    assert_eq!(of(Layer::Rest), ["Bound", "NotBook", "NotLogic", "NotPaying", "NotPulling", "NotSelf", "OpenFailed", "OwnChain", "Reentered", "SuccessorSet_", "ZeroCopy"]);
    assert_eq!(
        of(Layer::Own),
        [
            "AfterDeadline", "AfterExpiry", "AlreadyAffirmed", "AlreadyFounded", "AlreadyRecorded", "ApproveFailed", "BadBid", "BadIssue", "BadList", "BadNote", "BadPayer", "BadReceipt", "BadSale", "BadSeats", "BadWindow", "BeforeDeadline",
            "Closed", "Held", "ManagerGone", "ManagerStructural", "NoMajority", "NoProposal", "NotAdmitted", "NotAlone", "NotCompany", "NotCurrent", "NotFounded", "NotHolder", "NotLive", "NotPayer", "NotPending", "NotPoster", "NotRecorded",
            "NotWithdrawable", "NothingSold", "OrganFailed", "PullFailed", "SeatsChanged", "SeatsNotApproved", "TooEarly", "TooLate", "TransferFailed", "ZeroAddress",
        ]
    );
    let counts = [Layer::Own, Layer::Shell, Layer::Founding, Layer::Proposal, Layer::Rest].map(|l| of(l).len());
    assert_eq!((counts, counts.iter().sum::<usize>()), ([43, 1, 4, 3, 11], 62));
    assert_eq!(layer("Panic"), None);
}

#[test]
fn four_names_change_layer_by_where_they_are_answered() {
    let at = |house, entry, name, inside| layer_at(Door { house, entry }, name, inside);
    for (entry, name) in [("setSchedule", "BadWindow"), ("setSchedule", "BadOffset"), ("setSchedule", "BadMask"), ("setSuccessor", "ZeroAddress"), ("appoint", "ZeroAddress")] {
        assert!(entry_owns(House::Company, entry, name));
        assert_eq!(at(House::Company, entry, name, false), Some(Layer::Proposal), "victim: one whose schedule proposal is wrong and who is told the founding is");
    }
    assert_eq!(at(House::Company, "propose", "BadWindow", false), Some(Layer::Own));
    assert_eq!(at(House::Company, "found", "BadMask", false), Some(Layer::Founding));
    assert_eq!(at(House::Company, "transferSeats", "ZeroAddress", false), Some(Layer::Own));
    assert_eq!([(House::Book, "open"), (House::Wallet, "pay"), (House::Ledger, "pay")].map(|(h, e)| at(h, e, "NotCompany", false)), [Some(Layer::Own), Some(Layer::Rest), Some(Layer::Rest)]);
    assert_eq!([false, true].map(|inside| at(House::Company, "affirm", "Reentered", inside)), [Some(Layer::Rest), Some(Layer::Proposal)]);
}

fn entry_owns(house: House, name: &str, error: &str) -> bool {
    entry(house, name).is_some_and(|e| e.own.contains(&error))
}
