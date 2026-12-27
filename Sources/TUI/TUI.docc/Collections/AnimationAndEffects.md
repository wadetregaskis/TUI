# Animation and Effects

Animate changes, move views in and out with transitions, and draw on a schedule.

## Topics

### Essentials

- <doc:AnimatingChanges>
- <doc:AnimatingYourOwnView>

### Animating Changes

- ``withAnimation(_:_:)``
- ``Animation``
- ``Transaction``
- ``withTransaction(_:_:isolation:)``
- ``AnimationCompletion``
- ``CustomAnimation``
- ``TransactionKey``
- ``AnimationContext``
- ``withAnimation(_:completionCriteria:_:completion:isolation:)``
- ``withTransaction(_:_:_:)``

### Animatable Values

- ``Animatable``
- ``Animatable()``
- ``AnimatableIgnored()``
- ``VectorArithmetic``
- ``AnimatablePair``
- ``EmptyAnimatableData``
- ``AnimationStateKey``
- ``AnimatableValues``
- ``AnimationState``

### Transitions

- ``AnyTransition``
- ``Transition``
- ``TransitionPhase``
- ``TransitionProperties``
- ``OpacityTransition``
- ``MoveTransition``
- ``PushTransition``
- ``SlideTransition``
- ``ScaleTransition``
- ``OffsetTransition``
- ``AsymmetricTransition``
- ``IdentityTransition``
- ``BlurReplaceTransition``
- ``ContentTransition``
- ``GlassEffectTransition``
- ``TransitionSpace``

### Keyframes and Phases

- ``KeyframeAnimator``
- ``PhaseAnimator``
- ``Keyframes``
- ``KeyframeTimeline``
- ``KeyframeTrack``
- ``KeyframeTrackContent``
- ``KeyframesBuilder``
- ``KeyframeTrackContentBuilder``
- ``LinearKeyframe``
- ``SpringKeyframe``
- ``CubicKeyframe``
- ``MoveKeyframe``

### Matched Geometry and Effects

- ``View/matchedGeometryEffect(id:in:properties:anchor:isSource:)``
- ``MatchedGeometryProperties``
- ``VisualEffect``
- ``EmptyVisualEffect``
- ``ScrollTransitionConfiguration``
- ``ScrollTransitionPhase``

### Timelines

- ``TimelineView``
- ``TimelineViewDefaultContext``
- ``TimelineSchedule``
- ``TimelineScheduleMode``
- ``PeriodicTimelineSchedule``
- ``EveryMinuteTimelineSchedule``
- ``ExplicitTimelineSchedule``
- ``AnimationTimelineSchedule``

### Indicators

- ``IndicatorAnimationSpeed``
- ``IndicatorAnimations``
- ``IndicatorAnimationSpeeds``

### Animating a View That Draws Itself

- ``AnimatedColor``
- ``AnimatedRunAlpha``
