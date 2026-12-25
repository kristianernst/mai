set -eu
top=../frozen/Mai
agent="$top/Services/Agent"
{ sed -n '1,47p;101,189p' "$top/Core/Models/DomainModels.swift"; echo 'extension Track {'; sed -n '575,$p' "$top/UI/Components/SongStageCardView.swift"; } > ProbeDomain.swift
sed -n '1,190p' "$agent/MoodShelf.swift" > ProbeMood.swift
taskpolicy -b nice -n 20 xcrun swiftc -O -swift-version 6 -parse-as-library "$agent"/{Understanding,Crate,FollowUp,Direction}.swift "$top/Core/Songs/SongTitle.swift" Probe{Domain,Mood}.swift Apple.swift -o apple
