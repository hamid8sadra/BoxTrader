
//+------------------------------------------------------------------+
//| CBoxTrader_TestEA.mq5                                            |
//| Visual Strategy Tester for CBoxTrader                            |
//+------------------------------------------------------------------+
#property strict
#property version "1.10"

#include <BoxTrader\CBoxTrader_v02.mqh>

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+

input group "=== CBoxTrader Configuration ==="

 int    InpMagicNumber       = 1234;
 string InpComment           = "";

input group "=== Drawing Settings ==="

 int    InpBoxLevelsLength   = 50;
 int    InpBoxLevelsWidth    = 1;
 int    InpBoxBorderWidth    = 1;
 int    InpBoxFontSize       = 8;
 bool   InpDrawLines         = true;

input group "=== Trading Settings ==="

 string InpSymbol            = "";       // Empty = chart symbol
input double InpLot               = 0.05;
input double InpLotSlope          = 1.0;
 string InpNote              = "";
 string InpFiltersNames      = "";
 string InpFiltersValues     = "";

enum ENUM_BOX_PLACEMENT
{
   BOX_EXPLICIT_PRICES = 0,
   BOX_RELATIVE_TO_MARKET = 1
};

 ENUM_BOX_PLACEMENT InpPlacement = BOX_RELATIVE_TO_MARKET;

 double InpBuyStartPrice     = 0.0;
 double InpSellStartPrice    = 0.0;

input int    InpFirstStartPoints  = 100;
input int    InpDistancePoints    = 200;
input double InpPositionsDistanceSlope = 1.0;
input int    InpNumberOfPositions = 5;

input group "=== Automatic Exit Settings ==="

input double InpTargetProfit     = 10.0;
input double InpTolerableLoss    = 2.0;

//+------------------------------------------------------------------+
//| Constants                                                        |
//+------------------------------------------------------------------+

#define BUTTON_PLACE_CLOSE "CBT_TEST_PLACE_CLOSE"
#define BUTTON_EMERGENCY   "CBT_TEST_EMERGENCY"
#define BUTTON_PROFIT      "CBT_TEST_PROFIT"

// Keyboard virtual-key codes
//#define KEY_SPACE 32
#define KEY_V     86
#define KEY_B     66
#define KEY_N     78

//+------------------------------------------------------------------+
//| Global objects and state                                         |
//+------------------------------------------------------------------+

CBoxTrader g_box_trader;

string g_symbol = "";

string g_last_operation = "Not started";

datetime g_last_operation_time = 0;

//--- Exit modes

bool g_emergency_exit_active = false;
bool g_profit_exit_active    = false;

//--- Emergency exit price boundaries

double g_emergency_lower_price = 0.0;
double g_emergency_upper_price = 0.0;

//--- Keyboard debounce

ulong g_last_space_press_ms = 0;
ulong g_last_v_press_ms     = 0;
ulong g_last_n_press_ms     = 0;

//+------------------------------------------------------------------+
//| Count positions and pending orders belonging to this magic      |
//+------------------------------------------------------------------+

void GetTradeCounts(int &position_count,
                    int &order_count)
{
   position_count = 0;
   order_count = 0;

   //--- Positions

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if((int)PositionGetInteger(POSITION_MAGIC)
         != InpMagicNumber)
         continue;

      position_count++;
   }

   //--- Pending orders

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);

      if(ticket == 0)
         continue;

      if((int)OrderGetInteger(ORDER_MAGIC)
         != InpMagicNumber)
         continue;

      order_count++;
   }
}

//+------------------------------------------------------------------+
//| Check whether any trades belonging to this magic exist           |
//+------------------------------------------------------------------+

bool HasActiveTrades()
{
   int positions = 0;
   int orders = 0;

   GetTradeCounts(positions, orders);

   return (positions > 0 || orders > 0);
}

//+------------------------------------------------------------------+
//| Calculate total floating profit of this box                      |
//+------------------------------------------------------------------+

double GetBoxProfit()
{
   double total_profit = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if((int)PositionGetInteger(POSITION_MAGIC)
         != InpMagicNumber)
         continue;

      if(PositionGetString(POSITION_SYMBOL) != g_symbol)
         continue;

      total_profit += PositionGetDouble(POSITION_PROFIT);
      total_profit += PositionGetDouble(POSITION_SWAP);
   }

   return total_profit;
}

//+------------------------------------------------------------------+
//| Create a native chart button                                     |
//+------------------------------------------------------------------+

bool CreateButton(const string name,
                  const string text,
                  const int x,
                  const int y,
                  const int width,
                  const color background)
{
   if(ObjectFind(0, name) >= 0)
      ObjectDelete(0, name);

   if(!ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0))
   {
      Print("TestEA: Cannot create button: ", name,
            ". Error=", GetLastError());

      return false;
   }

   ObjectSetInteger(0, name, OBJPROP_CORNER,
                    CORNER_LEFT_UPPER);

   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);

   ObjectSetInteger(0, name, OBJPROP_XSIZE, width);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, 40);

   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);

   ObjectSetString(0, name, OBJPROP_FONT, "Arial");

   ObjectSetInteger(0, name, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, background);

   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR,
                    clrDarkGray);

   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);

   ObjectSetString(0, name, OBJPROP_TEXT, text);

   return true;
}

//+------------------------------------------------------------------+
//| Create all buttons                                               |
//+------------------------------------------------------------------+

bool CreateButtons()
{
   if(!CreateButton(
      BUTTON_PLACE_CLOSE,
      "PLACE",
      100, 30, 130,
      clrForestGreen))
      return false;

   if(!CreateButton(
      BUTTON_EMERGENCY,
      "EMERGENCY: OFF",
      240, 30, 150,
      clrDimGray))
      return false;

   if(!CreateButton(
      BUTTON_PROFIT,
      "PROFIT EXIT: OFF",
      400, 30, 150,
      clrDimGray))
      return false;

   UpdateButtons();

   ChartRedraw();

   return true;
}

//+------------------------------------------------------------------+
//| Update button appearance                                         |
//+------------------------------------------------------------------+

void UpdateButtons()
{
   //--- PLACE / CLOSE

   if(ObjectFind(0, BUTTON_PLACE_CLOSE) >= 0)
   {
      bool active = HasActiveTrades();

      ObjectSetString(
         0,
         BUTTON_PLACE_CLOSE,
         OBJPROP_TEXT,
         active ? "CLOSE" : "PLACE"
      );

      ObjectSetInteger(
         0,
         BUTTON_PLACE_CLOSE,
         OBJPROP_BGCOLOR,
         active ? clrFireBrick : clrForestGreen
      );

      ObjectSetInteger(
         0,
         BUTTON_PLACE_CLOSE,
         OBJPROP_STATE,
         false
      );
   }

   //--- Emergency Exit

   if(ObjectFind(0, BUTTON_EMERGENCY) >= 0)
   {
      ObjectSetString(
         0,
         BUTTON_EMERGENCY,
         OBJPROP_TEXT,
         g_emergency_exit_active
         ? "EMERGENCY: ON"
         : "EMERGENCY: OFF"
      );

      ObjectSetInteger(
         0,
         BUTTON_EMERGENCY,
         OBJPROP_BGCOLOR,
         g_emergency_exit_active
         ? clrRed
         : clrDimGray
      );

      ObjectSetInteger(
         0,
         BUTTON_EMERGENCY,
         OBJPROP_STATE,
         g_emergency_exit_active
      );
   }

   //--- Profit Exit

   if(ObjectFind(0, BUTTON_PROFIT) >= 0)
   {
      ObjectSetString(
         0,
         BUTTON_PROFIT,
         OBJPROP_TEXT,
         g_profit_exit_active
         ? "PROFIT EXIT: ON"
         : "PROFIT EXIT: OFF"
      );

      ObjectSetInteger(
         0,
         BUTTON_PROFIT,
         OBJPROP_BGCOLOR,
         g_profit_exit_active
         ? clrDarkGreen
         : clrDimGray
      );

      ObjectSetInteger(
         0,
         BUTTON_PROFIT,
         OBJPROP_STATE,
         g_profit_exit_active
      );
   }

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Display current state and last operation                         |
//+------------------------------------------------------------------+

void UpdateStatus()
{
   int positions = 0;
   int orders = 0;

   GetTradeCounts(positions, orders);

   bool active = (positions > 0 || orders > 0);

   string state = active ? "ACTIVE" : "INACTIVE";

   string placement =
      (InpPlacement == BOX_EXPLICIT_PRICES)
      ? "Explicit prices"
      : "Relative to market";

   string operation_time = "N/A";

   if(g_last_operation_time > 0)
   {
      operation_time = TimeToString(
         g_last_operation_time,
         TIME_DATE | TIME_SECONDS
      );
   }

   double box_profit = GetBoxProfit();

   string status = "";

   status += "CBoxTrader Test EA\n";
   status += "------------------------------\n";

   status += "Symbol: " + g_symbol + "\n";
   status += "Magic: " + IntegerToString(InpMagicNumber) + "\n";

   status += "Box state: " + state + "\n";

   status += "Open positions: "
             + IntegerToString(positions) + "\n";

   status += "Pending orders: "
             + IntegerToString(orders) + "\n";

   status += "Floating profit: "
             + DoubleToString(box_profit, 2) + "\n";

   status += "------------------------------\n";

   status += "Placement: " + placement + "\n";

   status += "Lot: " + DoubleToString(InpLot, 2) + "\n";

   status += "Levels per side: "
             + IntegerToString(InpNumberOfPositions) + "\n";

   status += "Distance: "
             + IntegerToString(InpDistancePoints) + " points\n";

   status += "------------------------------\n";

   status += "Emergency Exit: "
             + (g_emergency_exit_active ? "ON" : "OFF") + "\n";

   status += "Profit Exit: "
             + (g_profit_exit_active ? "ON" : "OFF") + "\n";

   status += "Profit target: "
             + DoubleToString(InpTargetProfit, 2) + "\n";

   status += "Emergency range: "
             + DoubleToString(g_emergency_lower_price,
                              (int)SymbolInfoInteger(g_symbol,
                                                     SYMBOL_DIGITS))
             + " - "
             + DoubleToString(g_emergency_upper_price,
                              (int)SymbolInfoInteger(g_symbol,
                                                     SYMBOL_DIGITS))
             + "\n";

   status += "------------------------------\n";

   status += "Last operation: " + g_last_operation + "\n";

   status += "Operation time: " + operation_time + "\n";

   status += "------------------------------\n";

   status += "SPACE: PLACE / CLOSE";
   status += "    V: EMERGENCY";
   status += "    N: PROFIT EXIT";

   Comment(status);

   UpdateButtons();
}

//+------------------------------------------------------------------+
//| Prepare emergency exit boundaries                                |
//+------------------------------------------------------------------+

bool PrepareEmergencyRange(double &lower_price,
                           double &upper_price)
{
   if(InpPlacement == BOX_EXPLICIT_PRICES)
   {
      lower_price = InpSellStartPrice;
      upper_price = InpBuyStartPrice;
   }
   else
   {
      MqlTick tick;

      if(!SymbolInfoTick(g_symbol, tick))
         return false;

      double point = SymbolInfoDouble(g_symbol, SYMBOL_POINT);

      lower_price = tick.bid
                    - InpFirstStartPoints * point;

      upper_price = tick.ask
                    + InpFirstStartPoints * point;
   }

   if(lower_price <= 0.0 || upper_price <= 0.0)
      return false;

   if(lower_price >= upper_price)
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| Place a box using actual CBoxTrader methods                      |
//+------------------------------------------------------------------+

bool PlaceBox()
{
   bool result = false;

   double lower_price = 0.0;
   double upper_price = 0.0;

   if(!PrepareEmergencyRange(lower_price, upper_price))
   {
      Print("TestEA: Invalid emergency exit boundaries.");

      return false;
   }

   if(InpPlacement == BOX_EXPLICIT_PRICES)
   {
      result = g_box_trader.PlantPositions(
         g_symbol,
         InpLot,
         InpFiltersNames,
         InpBuyStartPrice,
         InpSellStartPrice,
         InpDistancePoints,
         InpNumberOfPositions,
         InpFiltersValues,
         InpPositionsDistanceSlope,
         InpLotSlope
      );
   }
   else
   {
      result = g_box_trader.PlantPositions(
         g_symbol,
         InpLot,
         InpFiltersNames,
         InpFirstStartPoints,
         InpDistancePoints,
         InpNumberOfPositions,
         InpFiltersValues,
         InpPositionsDistanceSlope,
         InpLotSlope
      );
   }

   if(result)
   {
      g_emergency_lower_price = lower_price;
      g_emergency_upper_price = upper_price;

      Print("TestEA: Emergency range initialized: ",
            lower_price, " - ", upper_price);
   }

   return result;
}

//+------------------------------------------------------------------+
//| Close the box through CBoxTrader                                 |
//+------------------------------------------------------------------+

void CloseBox(const string reason)
{
   if(!HasActiveTrades())
      return;

   Print("TestEA: Closing box. Reason: ", reason);

   g_box_trader.CloseAllPositionsAndRemoveOrders();

   g_last_operation = reason;

   g_last_operation_time = TimeCurrent();

   // Emergency mode is automatically reset after its execution.
   // Profit mode intentionally remains active.

   g_emergency_exit_active = false;

   UpdateStatus();
}

//+------------------------------------------------------------------+
//| Handle PLACE / CLOSE                                             |
//+------------------------------------------------------------------+

void HandlePlaceCloseClick()
{
   if(HasActiveTrades())
   {
      CloseBox("Manual CLOSE requested");

      Print("TestEA: Manual CLOSE requested.");
   }
   else
   {
      bool result = PlaceBox();

      if(result)
      {
         g_last_operation = "PLACE accepted";

         Print("TestEA: PLACE accepted.");
      }
      else
      {
         g_last_operation = "PLACE failed";

         Print("TestEA: PLACE failed.");
      }

      g_last_operation_time = TimeCurrent();
   }

   UpdateStatus();
}

//+------------------------------------------------------------------+
//| Toggle Emergency Exit                                            |
//+------------------------------------------------------------------+

void ToggleEmergencyExit()
{
   g_emergency_exit_active = !g_emergency_exit_active;

   if(g_emergency_exit_active)
   {
      if(!HasActiveTrades())
      {
         g_emergency_exit_active = false;

         Print("TestEA: Emergency Exit requires an active box.");
      }
      else
      {
         Print("TestEA: Emergency Exit ACTIVATED.");
      }
   }
   else
   {
      Print("TestEA: Emergency Exit DEACTIVATED.");
   }

   UpdateStatus();
}

//+------------------------------------------------------------------+
//| Toggle Profit Exit                                                |
//+------------------------------------------------------------------+

void ToggleProfitExit()
{
   g_profit_exit_active = !g_profit_exit_active;

   Print("TestEA: Profit Exit ",
         g_profit_exit_active ? "ACTIVATED." : "DEACTIVATED.");

   UpdateStatus();
}

//+------------------------------------------------------------------+
//| Check Emergency Exit condition                                    |
//+------------------------------------------------------------------+

void CheckEmergencyExit()
{
   if(!g_emergency_exit_active)
      return;

   // If the box has been closed by another method,
   // automatically deactivate Emergency Exit.

   if(!HasActiveTrades())
   {
      g_emergency_exit_active = false;

      Print("TestEA: Emergency Exit automatically deactivated.");

      UpdateStatus();

      return;
   }

   //if(g_emergency_lower_price <= 0.0 ||
   //   g_emergency_upper_price <= 0.0)
   //   return;

   MqlTick tick;

   if(!SymbolInfoTick(g_symbol, tick))
      return;

   // Use the midpoint of Bid and Ask as the current price.

   double current_price = (tick.bid + tick.ask) * 0.5;

   // Price must enter the open interval between
   // the first Sell and the first Buy.

   if(current_price > g_emergency_lower_price &&
      current_price < g_emergency_upper_price &&
      MathAbs(GetBoxProfit())<= InpTolerableLoss)
   {
      Print("TestEA: Emergency Exit triggered.");
      //Print("Current price: ", current_price);
      //Print("Emergency range: ",
      //      g_emergency_lower_price,
      //      " - ",
      //      g_emergency_upper_price);

      CloseBox("Emergency Exit triggered");
   }
}

//+------------------------------------------------------------------+
//| Check automatic Profit Exit condition                             |
//+------------------------------------------------------------------+

void CheckProfitExit()
{
   if(!g_profit_exit_active)
      return;

   if(!HasActiveTrades())
      return;

   double profit = GetBoxProfit();

   if(profit >= InpTargetProfit)
   {
      Print("TestEA: Profit target reached.");
      Print("Current profit: ", profit);
      Print("Target profit: ", InpTargetProfit);

      CloseBox("Automatic Profit Exit triggered");
   }
}

//+------------------------------------------------------------------+
//| Handle chart button clicks                                       |
//+------------------------------------------------------------------+

void HandleChartButtonClick(const string button_name)
{
   if(button_name == BUTTON_PLACE_CLOSE)
   {
      HandlePlaceCloseClick();
   }
   else if(button_name == BUTTON_EMERGENCY)
   {
      ToggleEmergencyExit();
   }
   else if(button_name == BUTTON_PROFIT)
   {
      ToggleProfitExit();
   }

   UpdateButtons();

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Keyboard debounce                                                |
//+------------------------------------------------------------------+

bool IsDebounced(ulong &last_press_ms)
{
   ulong now_ms = GetTickCount64();

   if(last_press_ms > 0 &&
      now_ms - last_press_ms < 350)
      return true;

   last_press_ms = now_ms;

   return false;
}

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+

int OnInit()
{
   //--- Resolve symbol

   g_symbol = (InpSymbol == "") ? _Symbol : InpSymbol;

   if(!SymbolSelect(g_symbol, true))
   {
      Print("TestEA: Cannot select symbol ", g_symbol);

      return INIT_FAILED;
   }

   //--- Initialize CBoxTrader

   g_box_trader.OnCreate(
      InpMagicNumber,
      InpComment,
      InpBoxLevelsLength,
      InpBoxLevelsWidth,
      InpBoxBorderWidth,
      InpBoxFontSize,
      InpDrawLines
   );

   //--- Create buttons

   if(!CreateButtons())
      return INIT_FAILED;

   g_last_operation = "Initialized";

   g_last_operation_time = TimeCurrent();

   UpdateStatus();

   Print("CBoxTrader Test EA initialized.");
   Print("Trading symbol: ", g_symbol);
   Print("Magic number: ", InpMagicNumber);
   Print("Target profit: ", InpTargetProfit);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+

void OnDeinit(const int reason)
{
   ObjectDelete(0, BUTTON_PLACE_CLOSE);
   ObjectDelete(0, BUTTON_EMERGENCY);
   ObjectDelete(0, BUTTON_PROFIT);

   Comment("");

   ChartRedraw();

   Print("CBoxTrader Test EA deinitialized. Reason=", reason);
}

//+------------------------------------------------------------------+
//| Keyboard and chart events                                        |
//+------------------------------------------------------------------+

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   //--- Native button clicks

   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      HandleChartButtonClick(sparam);

      return;
   }

   //--- Keyboard events

   if(id != CHARTEVENT_KEYDOWN)
      return;

   int key = (int)lparam;

   // SPACE: PLACE / CLOSE

   if(key == KEY_B)
   {
      if(IsDebounced(g_last_space_press_ms))
         return;

      HandlePlaceCloseClick();
   }

   // V: Emergency Exit

   else if(key == KEY_V)
   {
      if(IsDebounced(g_last_v_press_ms))
         return;

      ToggleEmergencyExit();
   }

   // N: Profit Exit

   else if(key == KEY_N)
   {
      if(IsDebounced(g_last_n_press_ms))
         return;

      ToggleProfitExit();
   }

   UpdateStatus();

   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Expert tick                                                      |
//+------------------------------------------------------------------+

void OnTick()
{
   //--- Run actual CBoxTrader internal processing

   g_box_trader.OnTick();

   //--- Automatic exit conditions

   CheckEmergencyExit();

   CheckProfitExit();

   //--- Refresh displayed information

   UpdateStatus();
}

//+------------------------------------------------------------------+
