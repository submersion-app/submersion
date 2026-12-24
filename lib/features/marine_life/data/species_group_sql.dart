/// A condition that holds for a species and not for a group of animals
/// (issue #5692), where [speciesIdSql] is the column or expression holding
/// the entry's id.
///
/// A group ("Turtle") says what was seen without naming a species, so every
/// read that counts or ranks species adds this. A read that lists what was
/// seen does not.
String notGroupSql(String speciesIdSql) =>
    '$speciesIdSql NOT IN (SELECT id FROM species WHERE is_group = 1)';
