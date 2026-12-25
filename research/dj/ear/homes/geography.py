"""Names accepted by Direction, keyed by Wikidata countries. Group membership is a search rule."""

# The packer writes a dictionary of the recognized country and regional labels.
COUNTRIES = """
DK Danish 35 756617
SE Swedish 34
NO Norwegian 20
FI Finnish 33
IS Icelandic 189
DE German 183 713750 16957
FR French 142
IT Italian 38
ES Spanish 29
PT Portuguese 45
BR Brazilian 155
CU Cuban 241
GB British 145 21 22 25 26
IE Irish 27
US American 30
AU Australian 408
JP Japanese 17
KR Korean 884
NG Nigerian 1033
JM Jamaican 766
BE Belgian 31
GR Greek 41
TR Turkish 43
NL Dutch 55 29999
CA Canadian 16
MX Mexican 96
CO Colombian 739
AR Argentinian 414
PL Polish 36
UA Ukrainian 212
IN Indian 668
ZA South_African 258
GH Ghanaian 117
ML Malian 912
FO Faroese 4628
AT Austrian 40
"""
codes = {}
adjectives = {}
for line in COUNTRIES.strip().splitlines():
    iso, word, *ids = line.split()
    adjectives[iso] = word.replace("_", " ")
    for id in ids:
        codes["Q" + id] = iso
# Additional unambiguous Latin American and African countries can answer regional searches.
# These group labels do not imply an artist's language, ethnicity or style.
REGIONS = {
    "Latin": """CL298 PE419 EC736 VE717 UY77 PY733 BO750 DO786 PR1183 PA804 CR800 GT774 NI811 HN783 SV792 HT790""",
    "African": """BJ962 BF965 BW963 BI967 CM1009 CV1011 CF929 TD657 KM970 CG971 CD974 CI1008 DJ977 EG79 GQ983 ER986 SZ1050 ET115 GA1000 GM1005 GN1006 GW1007 KE114 LS1013 LR1014 LY1016 MG1019 MW1020 MR1025 MU1027 MA1028 MZ1029 NA1030 NE1032 RW1037 ST1039 SN1041 SC1042 SL1044 SO1045 SS958 SD1049 TZ924 TG945 TN948 UG1036 ZM953 ZW954 DZ262 AO916""",
}
for region, words in REGIONS.items():
    for item in words.split():
        codes["Q" + item[2:]] = item[:2]
        adjectives[item[:2]] = region
groups = {
    "Nordic": set("DK SE NO FI IS FO".split()),
    "Scandinavian": set("DK SE NO".split()),
    "Latin": set("BR CU MX CO AR".split()),
    "African": set("NG ZA GH ML".split()),
}
for iso, word in adjectives.items():
    if word in groups:
        groups[word].add(iso)
