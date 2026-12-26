package com.timios.corpspicks.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.R
import com.timios.corpspicks.core.Contest
import com.timios.corpspicks.core.Medal
import com.timios.corpspicks.core.Scoring

/** Point values come from Scoring, so this page can't drift from the real rules. */
@Composable
fun RulesScreen(go: Go) = Screen("How to Play", go, spacing = 14) {
    fun section(title: String, vararg rules: String) {
        item { SectionTitle(title) }
        for (rule in rules) item { Text(rule) }
    }
    item { Image(painterResource(R.drawable.logo), null, Modifier.fillMaxWidth().height(150.dp)) }
    item { Text("Predict the order of finish before the show. The closer you get, the more you score.", style = Type.body.copy(fontSize = poster(19).fontSize)) }
    item { Points(Scoring.EXACT_POINTS, "Exact place", "You picked them 3rd and they finished 3rd.", Palette.leaf) }
    item { Points(Scoring.OFF_BY_ONE_POINTS, "One place off", "You picked them 3rd and they finished 2nd or 4th.", Palette.chalk) }
    item { Points(Scoring.WINNER_BONUS, "Winner bonus", "Added when your first-place pick wins.", Palette.flare) }

    section("Score predictions", "Give any of your picks a score to earn extra points for how close you get.")
    for (tier in Scoring.scoreTiers) item {
        Points(tier.points, "Within ${tier.within.toString().removeSuffix(".0")}", "They scored ${score(88.45)} and you said ${score(88.45 + tier.within)}.", Palette.brass)
    }
    item { SectionTitle("Medals") }
    for (medal in Medal.entries) item {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            MedalImage(medal, 60.dp)
            Text("${(medal.threshold * 100).toInt()}% or more of a contest's points")
        }
    }
    section("Leagues",
        "Start a private league and share its code, or join one with a code you're given. You need to sign in to play in a league, but not to make picks.",
        "Players on iPhone and Android can be in the same league.",
        "Each league runs all season for one circuit. Every competition also has its own winner, adding up points from all of its classes.",
        "Championship events count double in season standings and competition results. Look for the Double points tag.",
        "Nobody can see your picks until the contest locks. After that, the whole league can.")
    section("Making picks",
        "Each class at a show is its own contest. Pick your top ${Contest.MAXIMUM_PICKS}, or everyone if fewer are competing.",
        "Your picks save as you make them. Any spots you leave open earn nothing.",
        "You can change picks until they lock. The lock time is shown under your picks.")
    section("Ties and changes",
        "If groups tie, either position counts as exact. Two groups tied for 2nd cover both 2nd and 3rd.",
        "When players tie on points, whoever's first-place score is closest to the winning score is ahead.",
        "A group that doesn't get a score earns nothing, wherever you placed it.",
        "If official scores are corrected, your points update to match.")
    item {
        Column {
            HelpLinks()
            Dim("Artwork by Mike Krejci")
            Dim("Corps Picks is an independent app. It isn't affiliated with or endorsed by DCI or WGI.")
        }
    }
}

@Composable
private fun Points(value: Int, title: String, example: String, color: Color) {
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).clip(RoundedCornerShape(12.dp)).background(Palette.panel).semantics(mergeDescendants = true) {}) {
        Box(Modifier.width(86.dp).fillMaxHeight().clip(Silk).background(color).padding(end = 10.dp), Alignment.Center) {
            Text("+$value", style = Type.large, color = Palette.night)
        }
        Column(Modifier.weight(1f).padding(14.dp, 12.dp), Arrangement.spacedBy(2.dp)) {
            Text(title, style = Type.title3)
            Dim(example)
        }
    }
}
