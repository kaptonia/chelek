use chelek::hexfmt::encode;
use chelek_literals::events;

const TOPICS: [(&str, &str, &str, usize); 43] = [
    ("Chelek", "Founded", "0xaa2e67233e81a819ac5ad206fd7b7ebaf64b409ba85aa7489079ed900a8e8aed", 1),
    ("Chelek", "Proposed", "0x6176523c4fd5fc7f6ea80ab47711fbea9b50e6a0672e312f86300b3d8d119fd6", 2),
    ("Chelek", "Objected", "0x4f84e654d1ddd84f490840dfc878b2a97258ce4c2af2d11f27f292772706238f", 2),
    ("Chelek", "Finalized", "0x839cf22e1ba87ce2f5b9bbf46cf0175a09eed52febdfaac8852478e68203c763", 1),
    ("Chelek", "Affirmed", "0x44ae703581bd91947527a8ddd4ed7bc1abc70e3e2c7de7eeec60b3ef2b1ccbc3", 2),
    ("Chelek", "Executed", "0x7271f8b3d48d26ccc839c0f424fe9e12fe4e058108b58c096c078659c7fbadf6", 2),
    ("Chelek", "Booked", "0x7725e7ff10d8b23269611d069644a270d1ac0182073732e9d53b78d35170b97f", 1),
    ("Chelek", "Withdrawn", "0xa4195c37c2947bbe89165f03e320b6903116f0b10d8cfdb522330f7ce6f9fa24", 2),
    ("Chelek", "Transferred", "0xd1ba4ac2e2a11b5101f6cb4d978f514a155b421e8ec396d2d9abaf0bb02917ee", 2),
    ("Chelek", "SeatsApproved", "0xfa69bf471c28f3c4915985ce36edb08e91e4eca2231a90a28536c791f9c073e2", 2),
    ("Chelek", "SeatsHeld", "0x0532d994b36009a1d393b4794bcea0a522b5501a82857a4c3f3f08496db522e4", 2),
    ("Chelek", "Minted", "0x5bcbf67114a04191904d1c88c4c557325d64a1faf9a32149c0841878c36bcacf", 1),
    ("Chelek", "Bound", "0x35a0a19507d72e756a50d0e49e3ae250717470dec0773b67a739bbe2b23031ce", 1),
    ("Chelek", "FundingAccepted", "0xe940efee555ded7f6175520e86ce93e289325e4d5a72e0c11f8dddd2e46a1e57", 2),
    ("Chelek", "ScheduleSet", "0xd8179cfaa4e56e945d19fd6948ac104586941ad537148edb3d30f93eee02cf7f", 0),
    ("Chelek", "IssueConsented", "0xb88e3a8fd037b99053a314e6666bb2b7b73f492fcad3a36265f4a45434bc4e09", 2),
    ("Chelek", "SuccessorSet", "0xbfc8d2cbd8e6c146b50c38aeb1d49839cabbcf0c4891377afa00ab64e2b22c29", 1),
    ("Chelek", "Appointed", "0xa56d867798c425d4e16ad1978cca3ab2b69e357e98986ea41126b7929611d8f0", 1),
    ("Chelek", "Dismissed", "0x97025d3b2b973f66d3759580d54e1a674d35c853c3aa168cc54ae43e44abe23d", 2),
    ("Chelek", "RetentionSet", "0x72548572867fa20827e8f5af027e1d8e528d5257d20b890ff719e8b74cd0b406", 1),
    ("Chelek", "Rescued", "0x8aec0ce3dadffacf4b7a963e0fed1ff2e6151b4c95d4a65acafa9d1299630402", 1),
    ("ChelekWallet", "Paid", "0x9def4e2802183d68ce90a6a226a2962b59298616c27165f12c4fbc5c84cdd778", 2),
    ("ChelekWallet", "Pulled", "0xe7604cacd688915900b1f2267bef2bcbf979d1b00df94edb2e22d1c18e99697e", 2),
    ("ChelekWallet", "Allowed", "0x001184123078cd58061e15db3b045089949811fe5ca4206cf0eab78f30f58b1b", 2),
    ("ChelekWallet", "Swept", "0x7b09c29f9106defeccc9ac3b823f3aad0b470d120e5df7aed033b5c43a4bf718", 2),
    ("ChelekWallet", "Funded", "0xb436c2bf863ccd7b8f63171201efd4792066b4ce8e543dde9c3e9e9ab98e216c", 1),
    ("ChelekBook", "Opened", "0x30adae56e824dbe94bc8ef71fb75f1f014546cf2913ebd822eb4464d2ffd31d1", 1),
    ("ChelekBook", "BidPlaced", "0x0be4a0139283e16357080545cee374f1b32b25163f6fce9055b7f025de8a19a4", 2),
    ("ChelekBook", "Filled", "0x9e21ccd3970dbda69357f4850577a59b104f040040093604d209c46faeacf329", 3),
    ("ChelekBook", "Withdrawn", "0xcf7d23a3cbe4e8b36ff82fd1b05b1b17373dc7804b4ebbd6e2356716ef202372", 2),
    ("ChelekBook", "Restored", "0xd679af656735e572534844c8b8bc52d05ad7be1a4049341fada68d84538f63b1", 2),
    ("ChelekBook", "Subscribed", "0xdda371f88a9aee4ad0639a8af1ab43ab19fdf162f6e03c590ab8569f500d7b37", 3),
    ("ChelekBook", "Frozen", "0x947f83ee06422de4e031014c28ffb0caf3da530eabeb8a004d9f972969b1b002", 3),
    ("ChelekBook", "Released", "0x55549733d871e582f6ccbc9874d762f15eafdac4a304fe57f0d1f015dee995a6", 2),
    ("ChelekBook", "Thawed", "0xdec9d7fef0a1e026216878f88c2b1cb94aa6b12f55a952a909e172b2a67a519f", 2),
    ("ChelekBook", "Locked", "0x076683aec298a729709feb26020bea4d6cd882a7cb996b55bab276ffc5e9ed60", 2),
    ("ChelekBook", "Collected", "0x5a059b398d6c31cb2f54ca3d49fd725b178b8b89bd6b497cc445eb370b7e4242", 2),
    ("ChelekBook", "Unlocked", "0xb8814802a164b708c68d5cc9456b53e5ffafe54215788fe66b08a21274d02afd", 2),
    ("ChelekBook", "MintFired", "0xe0d56e15e842c4efbc33876637b9f60f325ec1edf2093a0b900b009a3497eb50", 2),
    ("ChelekCopies", "Recorded", "0x926a3c89fdfb8f2519b4e45f9d9aa2abcb642607dfa4d8b0d1ee06b4764c60f6", 2),
    ("ChelekCopies", "Struck", "0xd595c457abcb066bf34f7b41cefc3cc3bd3e3960ed1b8738e5a32fcb465947c2", 2),
    ("GaleedSuccessionBook", "Declared", "0x1f95272e2b5561af5f8a778f5b3a086e4b1a07c640c92011712eec9f248f02c7", 2),
    ("GaleedSuccessionBook", "Acceded", "0x4486eef2c3fe5c17b0589612262282787f2bacad99bd69d32652ef1d95c0b6b4", 3),
];

#[test]
fn every_event_of_the_seven_contracts_is_known_by_its_first_topic() {
    let own: Vec<(&str, &str, String, usize)> = events::all().iter().map(|e| (e.contract, e.name, encode(&e.topic), e.indexed.iter().filter(|i| **i).count())).collect();
    assert_eq!(own.len(), TOPICS.len());
    for (contract, name, topic, indexed) in TOPICS {
        assert!(own.contains(&(contract, name, topic.to_string(), indexed)), "victim: a holder whose log of {contract}.{name} is read as another's or as none");
        let topic: [u8; 32] = chelek::hexfmt::decode(topic).and_then(|b| b.try_into().ok()).expect("a topic");
        assert_eq!(events::of_topic(&topic).map(|e| (e.contract, e.name)), Some((contract, name)));
        assert_eq!(events::topic_of(contract, name), Some(topic));
    }
    assert!(events::of_topic(&[0; 32]).is_none());
}

#[test]
fn the_two_events_of_one_name_are_told_apart_by_what_they_carry() {
    assert_ne!(events::topic_of("Chelek", "Withdrawn"), events::topic_of("ChelekBook", "Withdrawn"));
}
