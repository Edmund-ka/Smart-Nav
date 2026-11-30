# Argus: Speaker Script

**Length:** about 17 minutes, plus questions
**Speakers:** Edmund takes slides 1–8, Sydney takes 9–17, and Edmund returns for 18–20.

A small ▸ inside a paragraph means "press → here" on slides that build up step by step. Otherwise, just talk.

---

## 1 · Title (Edmund)

Good morning, everyone. I'd like you to picture something for a moment. You're walking across campus to a building you've never been to, and you can't see the path in front of you. You know roughly where the building is, but you don't know where the accessible entrance is, whether there are stairs along the way, or what to do if something is blocking the sidewalk. That's the situation we set out to help with. This is Argus, a hands-free navigation app that guides blind and low-vision pedestrians by voice. I'm Edmund Afunyah, this is Sydney Apenteng, and our advisor is Dr. Ali Sekmen. The animation behind me is the idea in a nutshell: a route across campus, and a voice that tells you "in 35 meters, turn right" before you get there. Today we want to show you how we designed it.

## 2 · Agenda

Here's how we'll get there. We'll start with the problem and why it matters, then move to what we're building and what it needs to do. Most of our time goes to the design, where we'll look at the system as a whole and then walk through each of its parts. We'll finish with what's working today and our plan for the rest of the year. So let's begin with the problem.

## 3 · Problem statement

Blind and low-vision people go to work, to shops, to appointments, and to classes just like everyone else. But a lot of what the rest of us take in at a glance isn't available to them. A blocked sidewalk, a street crossing, uneven pavement, or an unfamiliar entrance can turn a simple trip into a difficult one. Canes, guide dogs, and navigation apps already help a great deal, but they solve different problems. A map app can tell you to turn right; it can't tell you there are stairs ahead or that the door you need is around the side of the building. That's the gap we're focused on: bringing route directions and information about your surroundings together, and delivering them through sound and vibration. The need is broad, but we're starting with a place we can map carefully and test safely, which is our own TSU campus. And to be clear, Argus is meant to work alongside a cane or guide dog, not replace them.

## 4 · Solution: why campus navigation matters

So why start with campus? Because getting to class, to work, or to the library on your own is part of everyday independence, and campuses are surprisingly hard to walk. There are sidewalks, crossings, ramps, stairs, and buildings with several entrances where only one may be accessible. A route that simply points you toward a building leaves all of those decisions to you. On top of that, conditions change: construction appears, crowds gather, things block the path, even when the map itself stays the same. What people need is more than directions; they need a route they can actually use and a sense of what's coming up. That brings us to our goal.

## 5 · Goal and objectives

Our goal is to build a navigation system that combines campus map data, the sensors already in an iPhone, and, eventually, smart glasses, to guide blind and low-vision pedestrians around the TSU campus. To get there, we have four objectives. First, map the campus: find the sidewalks and accessible entrances and record them. Second, build the navigation app itself, which picks a destination, tracks where you are, plans a route, adjusts when you go off course, and speaks every instruction with a matching vibration. Third, connect smart glasses and teach the system to recognize campus landmarks with a camera. And fourth, test all of it on campus so we can measure how well it really works. These are our goals for the year, not finished results, and we'll be clear later about where we stand. First, though, we turned these objectives into specific requirements.

## 6 · Functional requirements

We broke the project into thirteen requirements, and the key point on this slide is that every one of them has an owner. Each color stands for one part of the system: blue for campus mapping, purple for route planning, teal for figuring out where you are, pink for speech and vibration, green for the glasses, orange for landmark recognition, and gold for testing. The Apple Watch is optional, and the last requirement covers the whole project: someone outside our team should be able to build and run Argus from our instructions. Keep these colors in mind, because you'll see them again on every slide that follows, starting with how all these pieces fit together.

## 7 · Architecture: how the system fits together

This slide is the heart of the design, so I'll build it up one piece at a time. The system lives in two places. On the left is the team laptop, where we prepare everything ahead of time, and on the right is the iPhone, where navigation actually happens. ▸ We start by preparing the campus. Campus Mapping takes existing maps and checks them by walking the routes in person, producing a map of walkable paths that gets packaged inside the app. Next semester, Model Training will add a small landmark-recognition model to that package as well. ▸ Once the app is running, the phone's sensors tell Positioning where you are, and Route Planning uses the campus map to find a path you can actually take. ▸ Guidance then brings it all together: it knows your destination, your route, and where you are right now, so it can speak each instruction just before you need it and add a vibration for each turn. ▸ Next semester we add the glasses. They'll pass along camera images and voice commands, Recognition will identify landmarks, and if the glasses ever disconnect, the phone simply takes over. The Apple Watch is an optional extra. ▸ Finally, Testing and Replay lets us record real walks and play them back through the app as if they were happening live. ▸ So here's the full picture. Almost everything runs on the phone, and each arrow is a clear connection between two parts, which means every piece can be built and tested on its own. That design was intentional, and the next slide explains why.

## 8 · Architecture decisions

Four decisions shaped this layout. First, the iPhone does the thinking. Positioning, routing, and guidance all happen on the phone, so if the glasses or watch fail, navigation keeps going. Second, we prepare the heavy data ahead of time, so the app doesn't depend on an internet connection while you're walking. Third, and this is the one I'd most like you to remember, we fail safely, not silently. If the app isn't sure where you are, or can't find an accessible route, it tells you instead of guessing. For someone who can't see where they are, a confident wrong direction is worse than no direction at all. And fourth, everything is replayable, so we can test the same walk over and over without going back outside each time. With that big picture in place, Sydney will take us inside each part.

---

## 9 · Subsystem index (Sydney)

Thanks, Edmund. We have eight parts to the system, and each one gets its own slide. They all read the same way: what comes in on the left, the steps in the middle in the order things happen, and what goes out on the right. The last step on each slide sums up the main idea. Three of these parts, Model Training, Recognition, and the Glasses, are planned for next semester, and the other five are already built. Let's start where all the data comes from: the campus map.

## 10 · Campus Mapping

Campus Mapping turns the physical campus into something the app can understand. ▸ We begin with existing map data from OpenStreetMap and campus sources, but we treat it as a rough draft, not the truth. ▸ That draft has over three thousand points and paths. For actual guidance, though, the app uses a much smaller route, from Boyd Hall to the library, that we've walked and checked in person. ▸ On that walk we took photos and confirmed details like the stairs, the turns, and whether the library's accessible door button actually works. ▸ We also run checks that show where the draft map has gaps, so we can survey those areas before connecting anything. ▸ The big idea is that the campus becomes a map of connected points and paths, but we keep the rough draft separate from what's been verified. We never send anyone down a path no one has walked. Once we have that map, the next step is teaching the app to recognize landmarks along it.

## 11 · Landmark Model Training (planned)

This part is planned for next semester. ▸ We'll take photos of landmarks like building signs, entrances, and crosswalks and label them. ▸ Then we'll train a small, fast recognition model on those photos. ▸ We'll test how accurate it is and how quickly it runs. ▸ And finally we'll convert it so it runs directly on the iPhone. ▸ The key idea is "train once, run on the phone." All the learning happens ahead of time, so the app doesn't need the internet while you walk. Now let's move from preparation to the live app, starting with the most basic question it has to answer: where are you?

## 12 · Positioning

Positioning works out where you are and how far along the route you've gone. ▸ It takes location updates from the phone's GPS, or from a simulation or recorded walk when we're testing, and handles them all the same way. ▸ It throws out readings that are too inaccurate or too old. ▸ Then it lines up your position with the route instead of just jumping to whichever path is closest, because GPS can drift near buildings. ▸ And if it isn't confident, it doesn't count that reading as progress and won't announce that you've arrived. ▸ So the main idea is confidence. This is the "fail safely" principle Edmund mentioned, put into practice. Once we know where you are, the next question is where to go.

## 13 · Route Planning

Route Planning finds a path you can actually walk. ▸ It loads the campus map that ships with the app. ▸ It checks that the map is complete and well formed before planning anything, and it never guesses a connection between paths that aren't linked. ▸ Then it searches for the best route, where "best" means short and accessible, so stairs can be avoided when there's a verified alternative. On our Boyd route there are stairs and no checked alternative yet, so the app warns you about them. ▸ From that route it works out where the turns are and when to announce them. ▸ And if you go off course, it's careful about rerouting and only does so from a point it's sure about. ▸ The key idea is that the shortest route isn't always the right one. Accessibility counts just as much as distance. Once we have the route, it has to be communicated to the person walking it.

## 14 · Accessible Interface and Guidance

This is everything the user hears, feels, and says. ▸ From the Home screen, you choose a destination and start or stop guidance. ▸ As you approach a turn, the app starts preparing you about 35 meters ahead, which gives you time to react. ▸ It speaks each turn and warning out loud, including a heads-up about the stairs at Boyd. ▸ It also vibrates: one pulse for a left turn and two for a right, so you can tell the direction without listening. We still need to test how well that works outside. ▸ Apple Watch support is planned as an optional extra. ▸ The main idea is to speak before the turn. An instruction that comes too late doesn't help anyone, so timing matters as much as the words. Next semester we want to go further and help people recognize where they are, which is what Recognition is for.

## 15 · Landmark Recognition (planned)

This is planned for next semester. ▸ The app will take images from the glasses camera, or the phone camera as a backup. ▸ It will run our landmark model right on the phone. ▸ But it only trusts a match if the model is confident and that landmark really is nearby on the map. ▸ When both agree, it announces the landmark once, without repeating itself. ▸ The idea is "trust, then verify." The camera and the map have to agree before Argus says anything. Those camera images come from the glasses, so let's look at how we connect to them.

## 16 · Glasses Connection (planned)

The glasses add helpful context, but they're never required. ▸ The app connects to Meta's smart glasses and keeps an eye on the connection. ▸ It passes camera images to Recognition. ▸ It passes voice commands to Guidance. ▸ It plays instructions through the glasses' open-ear speakers, so you can still hear what's around you. ▸ And if the glasses disconnect, the phone's own camera, microphone, and speaker take over, and navigation keeps going. ▸ In short: the glasses are optional, but navigation never is. That leaves one last question: how do we know all of this actually works?

## 17 · Testing and Replay

That's where testing comes in. ▸ During a test walk, the app records location and motion readings, and the walker marks key moments, like "turning right now." ▸ Later we can replay that walk through the exact same navigation logic as if it were happening live. ▸ Then we compare what the app did with what actually happened. On our latest check, it caught both right turns, but it missed the arrival on the original recording, and we'd rather be upfront about that. ▸ The next step is a supervised outdoor walk with a sighted companion on the updated route. ▸ After that we'll review the whole experience for accessibility and write down its limits. ▸ The idea is simple: walk once, test as many times as we need. With that, I'll hand it back to Edmund to show you what's running today.

---

## 18 · What runs today (Edmund)

Thanks, Sydney. These are screenshots from the app as it runs today. The Home screen provides live guidance on our verified route from Boyd Hall to the library, including the stairs warning. The Simulate screen lets us act out turns and wrong turns in a repeatable way, with spoken cues, so we can test without leaving the room. And the Record screen captures real walks that we can save and replay later. I want to be honest about one thing: the latest version still needs a supervised outdoor test. We haven't yet confirmed that someone can complete the route live, from start to finish, outside. That's exactly where our plan picks up.

## 19 · Future work: from prototype to a tested journey

Here's how we go from a working prototype to a fully tested journey, and each stage has a clear checkpoint before we move on. Right now, through December, we're mapping three to five campus routes, each checked by a second walker. In January and February we'll fine-tune live guidance and make sure going off course, recovering, and arriving all work outdoors. In March we'll bring in the glasses and landmark recognition, with the phone always ready as a backup. April is for supervised trials and accessibility testing, where we'll measure how accurate and helpful the guidance really is. And by May we'll deliver the finished product: the app, the campus data, the test results, and the guides. Our final checkpoint is that someone outside our team can set up and run Argus using only our documentation. The dates are our proposed schedule, and the glasses features depend on what Meta's tools support.

## 20 · Thank you / Questions

To bring it all together, Argus comes down to three ideas. Campus data with evidence, because we only guide people along paths we've actually walked. Guidance you can hear and feel, delivered before you need it. And evidence you can replay, so every result can be checked again. We'd like to thank Dr. Ali Sekmen, our advisor and professor, and Dr. Rogers, our Department Head, for their support throughout this project. Thank you for listening. We're happy to take your questions.

*(During questions, press G and jump to the architecture slide. It's the best place to answer most design questions.)*
