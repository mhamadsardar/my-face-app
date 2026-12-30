# MYFaces watchOS app + complications
Targets are in Runner.xcodeproj (tools/add_watch_targets.py, idempotent):
- MyFacesWatch: com.mohammed.myfaces.watchkitapp, embedded in Runner.app/Watch/
- MyFacesComplications: com.mohammed.myfaces.watchkitapp.watchkitextension,
  embedded in MyFacesWatch.app/PlugIns/, WidgetKit kinds steps/heart/battery/weather.
- meridian.watchface (tools/make_meridian_face.py) references those kinds.
Signing limit: unsigned IPA contains the watch app but iOS/watchOS will NOT
install it. No error-free install without signing: Apple Developer/TestFlight,
or free Apple ID sideload (AltStore/Sideloadly, 7 days). Once the signed app is
installed on iPhone + watch, Add meridian face -> confirm in Watch app ->
sub-dials work, no 'Complications Not Available'.
