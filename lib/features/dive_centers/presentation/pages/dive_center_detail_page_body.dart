part of 'dive_center_detail_page.dart';

/// The dive centre page's body for [stored], the centre as stored (or a new
/// centre's seed): its cards, framed for editing in place, in the bar or the
/// list pane.
extension _DiveCenterDetailPageBody on _DiveCenterDetailPageState {
  Widget _centerPage(DiveCenter stored) {
    openUnlockedOnce(stored);
    final center = shownRecord(stored);
    final units = ref.watch(unitFormatterProvider);
    final body = SingleChildScrollView(
      controller: DetailScrollController.maybeOf(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (center.hasCoordinates || _showsWhileEmpty(DiveCenterCardId.map))
            _framed(
              DiveCenterCardId.map,
              center.hasCoordinates
                  ? Stack(
                      children: [
                        _MapSection(center: center),
                        Positioned(
                          top: 24,
                          left: 24,
                          child: Material(
                            shape: const StadiumBorder(),
                            child: _pencil(DiveCenterCardId.map),
                          ),
                        ),
                      ],
                    )
                  : const SizedBox(height: 16),
            ),
          _framed(
            DiveCenterCardId.header,
            _HeaderSection(
              center: center,
              pencil: _pencil(DiveCenterCardId.header),
            ),
          ),
          // Tags (issue #5286): left out while there are none and the page
          // is locked.
          if (isSittingOpen ||
              (ref
                          .watch(
                            tagsForItemProvider((
                              scope: TagScope.centers,
                              itemId: stored.id,
                            )),
                          )
                          .value ??
                      const [])
                  .isNotEmpty) ...[
            const Divider(height: 32),
            _framed(
              DiveCenterCardId.tags,
              DiveCenterTagsSection(
                centerId: stored.id,
                shown: maybeEditController?.session,
              ),
            ),
          ],
          // Its people (issue #5814): the members of the buddy groups linked
          // to it, read only; nothing when no group links it.
          _calculated(DiveCenterPeopleSection(centerId: stored.id)),
          const Divider(height: 32),
          _framed(
            DiveCenterCardId.contact,
            _ContactSection(
              center: center,
              units: units,
              pencil: _pencil(DiveCenterCardId.contact),
              // Shown though empty while brought in from the strip, or,
              // unlocked, while it holds a value it cannot show (one
              // fill time), so it can be reached to fix it.
              showEmpty:
                  _showsWhileEmpty(DiveCenterCardId.contact) ||
                  (isSittingOpen &&
                      !diveCenterEditCards[DiveCenterCardId.contact]!.isEmpty(
                        center,
                      )),
            ),
          ),
          // Opening hours (issue #4667): left out while there are none.
          if (!(center.openingHours?.isEmpty ?? true) ||
              _showsWhileEmpty(DiveCenterCardId.openingHours)) ...[
            const Divider(height: Spacing.s32),
            _framed(
              DiveCenterCardId.openingHours,
              DiveCenterOpeningHoursSection(
                center: center,
                pencil: _pencil(DiveCenterCardId.openingHours),
              ),
            ),
          ],
          if (center.notes.isNotEmpty ||
              _showsWhileEmpty(DiveCenterCardId.notes)) ...[
            const Divider(height: 32),
            _framed(
              DiveCenterCardId.notes,
              _NotesSection(
                notes: center.notes,
                pencil: _pencil(DiveCenterCardId.notes),
              ),
            ),
          ],
          // Its stamp (issue #6013): left out while there is none, unless
          // brought in from the strip.
          if (drawableStamp(center.stampSvg) != null ||
              _showsWhileEmpty(DiveCenterCardId.stamp)) ...[
            const Divider(height: Spacing.s32),
            _framed(
              DiveCenterCardId.stamp,
              DiveCenterStampSection(
                center: center,
                pencil: _pencil(DiveCenterCardId.stamp),
              ),
            ),
          ],
          // The center's own photos (issue #1744): left out while there are
          // none and the page is locked; unlocked, the card is there to add
          // them. A center not yet created has none to link.
          if (!isCreating &&
              (isSittingOpen ||
                  (ref.watch(mediaForDiveCenterProvider(stored.id)).value ??
                          const [])
                      .isNotEmpty)) ...[
            const Divider(height: Spacing.s32),
            _framed(
              DiveCenterCardId.photos,
              DiveCenterPhotosSection(
                center: center,
                shown: maybeEditController?.session,
              ),
            ),
          ],
          const Divider(height: 32),
          _framed(
            DiveCenterCardId.documents,
            DocumentsSection<DiveCenter>(
              owner: DocumentOwner(DocumentOwnerKind.diveCenter, stored.id),
            ),
          ),
          // A centre not yet created has no gear kept there and no dives.
          if (!isCreating) _calculated(GearHereSection(centerId: stored.id)),
          // Gear bought here (issue #5140); nothing when there is none.
          if (!isCreating)
            _calculated(
              GearBoughtFromSection(
                centerId: stored.id,
                title: context.l10n.equipment_boughtHere_title,
                frame: GearBoughtFromFrame.divided,
              ),
            ),
          // And gear sold here (issue #6254).
          if (!isCreating)
            _calculated(
              GearBoughtFromSection(
                role: GearContactRole.buyer,
                centerId: stored.id,
                title: context.l10n.equipment_soldHere_title,
                frame: GearBoughtFromFrame.divided,
              ),
            ),
          const Divider(height: 32),
          _framed(
            DiveCenterCardId.rentalGear,
            RentalGearSection(
              centerId: stored.id,
              shown: maybeEditController?.session,
            ),
          ),
          // Prices (issue #5286): left out while there are none and the
          // page is locked; unlocked, the card is there to add them.
          if (isSittingOpen ||
              (ref.watch(diveCenterPricesProvider(stored.id)).value ?? const [])
                  .isNotEmpty) ...[
            const Divider(height: 32),
            _framed(
              DiveCenterCardId.prices,
              PricesSection(
                center: center,
                shown: maybeEditController?.session,
              ),
            ),
          ],
          const Divider(height: 32),
          // Media from the dives logged with the center (issue #1744),
          // decided from a count, so a center without any leaves no gap.
          if (!isCreating) ..._mediaFromDives(stored.id),
          if (!isCreating) _calculated(_DivesSection(centerId: stored.id)),
          const SizedBox(height: 32),
        ],
      ),
    );

    if (widget.embedded) {
      final header = _buildEmbeddedHeader(context, center, stored: stored);
      return editPane(header: header, shown: center, content: body);
    }

    final bar = AppBar(
      title: Text(center.name),
      actions: [lockButton(center), _buildMoreMenu(context, center)],
    );
    return editScaffold(
      record: stored,
      shown: center,
      lockedBar: bar,
      unlockedActions: [_buildMoreMenu(context, center)],
      content: body,
    );
  }

  /// The Media from dives card (issue #1744) and the gap under it, or
  /// nothing while the center's dives hold no media. Selected down to the
  /// number, so a media write that reloads the count without changing it
  /// does not rebuild the page.
  List<Widget> _mediaFromDives(String centerId) {
    final scope = DiveMediaScope.diveCenter(centerId);
    final count = ref.watch(
      mediaCountFromDivesProvider(scope).select((count) => count.value ?? 0),
    );
    if (count == 0) return const [];
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
        child: _calculated(
          // Keyed by center: another center picked in the master list would
          // otherwise inherit the card's Show all state.
          DivePhotosCard(
            key: ValueKey('divePhotos-$centerId'),
            scope: scope,
            count: count,
          ),
        ),
      ),
      const SizedBox(height: Spacing.s8),
    ];
  }
}
