// The simulator's side of the AI script's "wtoNav" requests: the same navigation engine and
// request protocol as the game (native/wto-nav), fed from the simulated level's pack.
#pragma once

#include <string>

namespace wto_sim {

// The pack load_map will read; the level name is reported back to the script.
void nav_set_pack(const std::string & packPath, const std::string & level);

// Optional mission vantage parameters (`<mapsDir>/vantage/<level>.<mission>.<variant>.wtovant`).
void nav_set_vantage(const std::string & mapsDir, const std::string & mission, const std::string & variant);

// Answers one request. Both are "key=value" lines; the reply holds only the values written back.
std::string nav_request(const std::string & request);

}
